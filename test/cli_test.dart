@Timeout(Duration(minutes: 2))
library;

// Dart imports:
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/files.dart' as files;
import 'package:tidy_imports/src/setup.dart' show mcpInstructions, sortHook;
import 'package:tidy_imports/tidy_imports.dart' as tidy;

/// End-to-end tests for `bin/tidy_imports.dart`.
///
/// The rest of the suite exercises the pure functions in `lib/`; these cover
/// what only the binary does: writing files, honoring read-only modes, exit
/// codes, line-ending preservation, and config discovery.
void main() {
  late Directory build;
  late String cli;
  late Directory temp;

  // Compiled once: `dart run` on the source costs over a second a call, and
  // this file makes hundreds of them.
  setUpAll(() {
    build = Directory.systemTemp.createTempSync('tidy_imports_cli_build_');
    cli = '${build.path}/tidy_imports.dill';
    final compiled = Process.runSync(Platform.resolvedExecutable,
        ['compile', 'kernel', 'bin/tidy_imports.dart', '-o', cli]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
  });

  tearDownAll(() => build.deleteSync(recursive: true));

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tidy_imports_cli_');
    Directory('${temp.path}/lib').createSync(recursive: true);
    File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n');
  });

  tearDown(() => temp.deleteSync(recursive: true));

  ProcessResult run([List<String> args = const []]) => Process.runSync(
        Platform.resolvedExecutable,
        [cli, ...args],
        workingDirectory: temp.path,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );

  File libFile(String name) => File('${temp.path}/lib/$name');

  /// A project with two packages out of its folder, as `pub get` leaves them
  /// (#313): `http`, which its pubspec lists, and `collection_x`, which only
  /// `http` would (a transitive one). They sit in a hidden folder, which the
  /// walk of the project skips, and `.dart_tool/package_config.json` points at
  /// them. `Client` is in the project and in both packages; `Lazy` is only in
  /// `collection_x`. In `http`, `http.dart` shows `Client` only, and
  /// `browser.dart` exports everything of the file that declares it and
  /// `Hidden`.
  void fakeDependencies() {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    write('pubspec.yaml', 'name: demo\ndependencies:\n  http: any\n');
    write('.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "demo", "rootUri": "../", "packageUri": "lib/"},
  {"name": "http", "rootUri": "../.deps/http/", "packageUri": "lib/"},
  {"name": "collection_x", "rootUri": "../.deps/collection_x/",
   "packageUri": "lib/"}
]}
''');
    write(
        '.deps/http/lib/http.dart', "export 'src/client.dart' show Client;\n");
    write('.deps/http/lib/browser.dart', "export 'src/client.dart';\n");
    write(
        '.deps/http/lib/src/client.dart', 'class Client {}\nclass Hidden {}\n');
    write('.deps/collection_x/lib/collection_x.dart',
        'class Client {}\nclass Lazy {}\n');
    write('lib/client.dart', 'class Client {}\n');
  }

  /// Adds Flutter to [fakeDependencies]: a library that exports `dart:ui`,
  /// which is in the engine's package, sky_engine.
  void fakeFlutter() {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    write('pubspec.yaml',
        'name: demo\ndependencies:\n  flutter:\n    sdk: flutter\n');
    write('.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "demo", "rootUri": "../", "packageUri": "lib/"},
  {"name": "flutter", "rootUri": "../.deps/flutter/", "packageUri": "lib/"},
  {"name": "sky_engine", "rootUri": "../.deps/sky_engine/",
   "packageUri": "lib/"}
]}
''');
    write('.deps/flutter/lib/painting.dart',
        "export 'src/painting/basic_types.dart';\n");
    write('.deps/flutter/lib/src/painting/basic_types.dart',
        "export 'dart:ui' show Color;\n");
    write('.deps/sky_engine/lib/ui/ui.dart',
        "library dart.ui;\n\npart 'painting.dart';\n");
    write('.deps/sky_engine/lib/ui/painting.dart',
        'part of dart.ui;\n\nclass Color {}\n');
  }

  /// Adds to [fakeDependencies] a workspace member, packages/one, whose
  /// pubspec does not list the root's http.
  void workspaceMember() {
    File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\nworkspace:\n  - packages/one\ndependencies:\n'
        '  http: any\n');
    File('${temp.path}/packages/one/pubspec.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync('name: one\nresolution: workspace\n');
    File('${temp.path}/packages/one/lib/b.dart').createSync(recursive: true);
  }

  void setReadOnly(File file, bool readOnly) {
    final result = Platform.isWindows
        ? Process.runSync('attrib', [
            readOnly ? '+R' : '-R',
            file.absolute.path.replaceAll('/', r'\'),
          ])
        : Process.runSync('chmod', [readOnly ? '444' : '644', file.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  const unsorted = "import 'package:demo/z.dart';\n"
      "import 'dart:io';\n"
      '\n'
      'void main() {}\n';

  const sorted = '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''';

  test('sorts and writes a dart file', () {
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    final result = run();

    expect(result.exitCode, 0);
    expect(file.readAsStringSync(), sorted);
  });

  test('sortImports with default options writes what the CLI writes (#143)',
      () {
    const source = "export 'src/b.dart';\n"
        "import 'src/a.dart';\n"
        "import 'package:http/http.dart';\n"
        "import 'package:demo/z.dart';\n"
        "import 'dart:io';\n"
        "import 'package:demo/z.dart';\n"
        '\n'
        'void main() {}\n';
    final file = libFile('main.dart')..writeAsStringSync(source);

    expect(run().exitCode, 0);
    expect(
      file.readAsStringSync(),
      tidy.sortImports(const LineSplitter().convert(source), 'demo').sortedFile,
    );
  });

  test('runs without a pubspec.lock (pub workspace)', () {
    libFile('main.dart').writeAsStringSync(unsorted);

    expect(File('${temp.path}/pubspec.lock').existsSync(), isFalse);
    expect(run().exitCode, 0);
  });

  test('--dry-run reports without writing', () {
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    final result = run(['--dry-run']);

    expect(result.exitCode, 0);
    expect(file.readAsStringSync(), unsorted);
    expect(result.stdout, contains('Would sort'));
  });

  test('--exit-if-changed fails and names every unsorted file', () {
    libFile('a.dart').writeAsStringSync(unsorted);
    libFile('b.dart').writeAsStringSync(unsorted);

    final result = run(['--exit-if-changed']);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('a.dart'));
    expect(result.stdout, contains('b.dart'));
    expect(libFile('a.dart').readAsStringSync(), unsorted);
  });

  test('--format=github marks each unsorted file for GitHub (#78)', () {
    libFile('a.dart').writeAsStringSync(unsorted);
    libFile('ok.dart').writeAsStringSync(sorted);

    final result = run(['--exit-if-changed', '--format=github']);

    expect(result.exitCode, 1);
    final annotations = (result.stdout as String)
        .split('\n')
        .where((line) => line.startsWith('::'))
        .toList();
    expect(annotations, hasLength(1), reason: 'ok.dart is sorted');
    expect(
      annotations.single,
      matches(RegExp(r'^::error file=.*lib[/\\]a\.dart,line=1::Imports are '
          r'not sorted\. Run dart run tidy_imports\.$')),
    );
    expect(result.stdout, contains('Needs sorting: /lib/a.dart'),
        reason: 'the log still names the file');
  });

  test('--diff prints what --dry-run and --exit-if-changed would change', () {
    libFile('a.dart').writeAsStringSync(unsorted);
    libFile('b.dart').writeAsStringSync(sorted);
    File('${temp.path}/pubspec.yaml')
        .writeAsStringSync('name: demo\ndependencies:\n  b: any\n  a: any\n');

    for (final mode in ['--dry-run', '--exit-if-changed']) {
      final result = run([mode, '--diff', '--sort-pubspec']);

      expect(result.exitCode, mode == '--dry-run' ? 0 : 1);
      expect(
        result.stdout,
        contains('--- a/lib/a.dart\n'
            '+++ b/lib/a.dart\n'
            '@@ -1,4 +1,7 @@\n'
            "-import 'package:demo/z.dart';\n"
            '+// Dart imports:\n'
            " import 'dart:io';\n"
            ' \n'
            '+// Project imports:\n'
            "+import 'package:demo/z.dart';\n"
            '+\n'
            ' void main() {}\n'),
      );
      expect(result.stdout, isNot(contains('b.dart\n')));
      expect(
        result.stdout,
        contains('--- a/pubspec.yaml\n'
            '+++ b/pubspec.yaml\n'
            '@@ -1,4 +1,4 @@\n'
            ' name: demo\n'
            ' dependencies:\n'
            '-  b: any\n'
            '   a: any\n'
            '+  b: any\n'),
      );
      expect(libFile('a.dart').readAsStringSync(), unsorted);
    }
  });

  test('--diff shows CRLF, a missing final newline and the BOM (#102)', () {
    final file = libFile('main.dart')
      ..writeAsBytesSync([
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode(unsorted.trimRight().replaceAll('\n', '\r\n')),
      ]);

    final diff = run(['--dry-run', '--diff']).stdout as String;

    expect(diff, contains('-void main() {}\n\\ No newline at end of file\n'));
    expect(diff, contains('+void main() {}\r\n'));
    // The file opens with the mark before and after, so both sides carry it.
    expect(diff, contains("-\uFEFFimport 'package:demo/z.dart';\r\n"));
    expect(diff, contains('+\uFEFF// Dart imports:\r\n'));
    expect(file.readAsBytesSync().take(3), [0xEF, 0xBB, 0xBF]);
  });

  test('a file named as an argument is the only file sorted (#47)', () {
    File('${temp.path}/packages/app/pubspec.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync('name: app\n');
    final others = [
      File('${temp.path}/packages/app/lib/main.dart'),
      libFile('mainxdart.dart'),
    ];
    final main = libFile('main.dart');

    for (final arg in [
      'lib/main.dart',
      './lib/main.dart',
      main.absolute.path,
      if (Platform.isWindows) r'lib\main.dart',
    ]) {
      for (final file in [main, ...others]) {
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(unsorted);
      }

      final result = run([arg]);

      expect(result.exitCode, 0, reason: '$arg: ${result.stderr}');
      expect(main.readAsStringSync(), sorted, reason: arg);
      for (final other in others) {
        expect(other.readAsStringSync(), unsorted,
            reason: '$arg also matched ${other.path} as a regex');
      }
    }

    final report = run(['--report', '--format=json', 'lib/main.dart']);
    expect(
      ((jsonDecode(report.stdout as String) as Map)['files'] as List)
          .map((f) => f['path']),
      ['lib/main.dart'],
    );
  });

  test('preserves CRLF line endings', () {
    final file = libFile('main.dart')
      ..writeAsStringSync(unsorted.replaceAll('\n', '\r\n'));

    expect(run().exitCode, 0);
    expect(file.readAsStringSync(), sorted.replaceAll('\n', '\r\n'));
  });

  test('honors ignored_files from the pubspec config block', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  ignored_files:
    - \\.g\\.dart\$
''');
    final generated = libFile('model.g.dart')..writeAsStringSync(unsorted);
    final normal = libFile('main.dart')..writeAsStringSync(unsorted);

    expect(run().exitCode, 0);
    expect(generated.readAsStringSync(), unsorted);
    expect(normal.readAsStringSync(), sorted);
  });

  group('include_files (#24)', () {
    File at(String path, [String content = unsorted]) =>
        File('${temp.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(content);

    void configure(String options) =>
        File('${temp.path}/pubspec.yaml').writeAsStringSync(
          'name: demo\ntidy_imports:\n$options',
        );

    test('library discovery combines extra directories and inclusion regexes',
        () {
      final standard = at('lib/main.dart');
      final reportOnly = at('tool/check.dart');
      final included = at('apps/main.dart');
      at('unselected/main.dart');
      for (final root in [temp.path, '${temp.path}/']) {
        final discovered = files.dartFiles(
          root,
          [],
          extraDirectories: ['tool'],
          includeFiles: ['^/apps/'],
        );
        expect(
          discovered.values.map((f) => f.resolveSymbolicLinksSync()),
          unorderedEquals([
            standard.resolveSymbolicLinksSync(),
            reportOnly.resolveSymbolicLinksSync(),
            included.resolveSymbolicLinksSync(),
          ]),
        );
        final filtered = files.dartFiles(
          root,
          ['apps/'],
          extraDirectories: ['tool'],
          includeFiles: ['^/apps/'],
        );
        expect(filtered.values.single.resolveSymbolicLinksSync(),
            included.resolveSymbolicLinksSync());
      }
    });

    test('patterns see the project-relative path (#65)', () {
      final root = Directory('${temp.path}/contest_app')..createSync();
      for (final path in ['lib/a.dart', 'test/b_test.dart']) {
        File('${root.path}/$path').createSync(recursive: true);
      }
      List<String> matched(String pattern) => [
            for (final file in files.dartFiles(root.path, [pattern]).keys)
              files.toPosix(file).split('/').last,
          ];

      expect(matched('test'), ['b_test.dart'],
          reason: '`test` is in the folder name, not in lib/a.dart');
      expect(matched('^/lib/'), ['a.dart']);
    });

    test('extends the standard selection with folders and exact files', () {
      configure(r'''
  include_files:
    - ^/apps/
    - ^/scripts/example\.dart$
    - ^/root\.dart$
    - /lib/
    - /apps/mobile/
''');
      final selected = [
        for (final dir in [
          'lib',
          'src',
          'bin',
          'test',
          'tests',
          'test_driver',
          'integration_test',
          'packages',
        ])
          at('$dir/a.dart'),
        at('apps/mobile/lib/main.dart'),
        at('apps/web/lib/main.dart'),
        at('scripts/example.dart'),
        at('root.dart'),
      ];
      final untouched = [
        at('scripts/exampleXdart.dart'),
        at('scripts/example.dart.bak'),
        at('scripts/other.dart'),
        at('other/main.dart'),
        at('apps/readme.txt'),
      ];
      final result = run(['--strict-config']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stderr, isEmpty);
      for (final file in selected) {
        expect(file.readAsStringSync(), sorted, reason: file.path);
      }
      for (final file in untouched) {
        expect(file.readAsStringSync(), unsorted, reason: file.path);
      }
      expect(result.stdout, contains('${selected.length} dart files'));
      expect(run(['--exit-if-changed']).exitCode, 0);
    });

    test('absent, empty and ignored config keep the standard selection', () {
      final standard = at('lib/main.dart');
      final extra = at('apps/mobile/lib/main.dart');
      for (final options in ['', '  include_files: []\n']) {
        configure(options);
        standard.writeAsStringSync(unsorted);
        expect(run().exitCode, 0);
        expect(standard.readAsStringSync(), sorted);
        expect(extra.readAsStringSync(), unsorted);
      }
      configure('  include_files: [/apps/]\n');
      expect(run(['--ignore-config']).exitCode, 0);
      expect(extra.readAsStringSync(), unsorted);
    });

    test('standalone replaces pubspec inclusions without merging', () {
      configure('  include_files: [/apps/]\n');
      at('tidy_imports.yaml', 'include_files: [/scripts/]\n');
      final app = at('apps/main.dart');
      final script = at('scripts/main.dart');
      expect(run().exitCode, 0);
      expect(app.readAsStringSync(), unsorted);
      expect(script.readAsStringSync(), sorted);
    });

    test('exclusions win and positional patterns narrow the combined set', () {
      configure(r'''
  include_files: [/apps/]
  ignored_files:
    - \.g\.dart$
''');
      final standard = at('lib/main.dart');
      final selected = at('apps/mobile/main.dart');
      final generated = at('apps/mobile/model.g.dart');
      final other = at('apps/web/main.dart');
      expect(run(['apps/mobile/']).exitCode, 0);
      expect(selected.readAsStringSync(), sorted);
      for (final file in [standard, generated, other]) {
        expect(file.readAsStringSync(), unsorted);
      }
    });

    test('read-only modes cover added files without writing', () {
      configure('  include_files: [/apps/]\n');
      final file = at('apps/mobile/main.dart');
      for (final mode in ['--dry-run', '--exit-if-changed']) {
        final result = run([mode]);
        expect(result.exitCode, mode == '--dry-run' ? 0 : 1);
        expect(result.stdout, contains('main.dart'));
        expect(file.readAsStringSync(), unsorted);
      }
    });

    test('invalid regex fails before writes, even with nothing to scan', () {
      configure("  include_files: ['[']\n");
      for (final withFile in [false, true]) {
        if (withFile) at('lib/main.dart');
        for (final args in [
          <String>[],
          ['--report', '--format=json']
        ]) {
          final result = run(args);
          expect(result.exitCode, 1);
          expect(result.stderr, contains('invalid include_files entry'));
          expect(result.stderr, isNot(contains('#0 ')));
        }
      }
      expect(libFile('main.dart').readAsStringSync(), unsorted);
    });

    test('strict config refuses an invalid list before writes', () {
      configure('  include_files: [/apps/, 42]\n');
      final file = at('apps/main.dart');
      final result = run(['--strict-config']);
      expect(result.exitCode, 1);
      expect(result.stderr, contains('include_files'));
      expect(file.readAsStringSync(), unsorted);
    });

    test('broad inclusions still skip hidden directories and build output', () {
      configure("  include_files: ['.*']\n");
      at('apps/mobile/pubspec.yaml', 'name: mobile\n');
      final excluded = [
        at('.dart_tool/cache.dart'),
        at('build/generated.dart'),
        at('apps/mobile/.dart_tool/cache.dart'),
        at('apps/mobile/build/generated.dart'),
      ];
      final source = at('apps/mobile/lib/src/build/source.dart');
      expect(run().exitCode, 0);
      // The file belongs to `mobile`, so `package:demo/` is another package.
      expect(
        source.readAsStringSync(),
        sorted.replaceFirst('// Project imports:', '// Package imports:'),
      );
      for (final file in excluded) {
        expect(file.readAsStringSync(), unsorted, reason: file.path);
      }
    });

    test('inclusions never follow directory or file links', () {
      configure("  include_files: ['.*']\n");
      final outside = Directory.systemTemp.createTempSync('tidy_include_link_');
      addTearDown(() => outside.deleteSync(recursive: true));
      final foreign = File('${outside.path}/plugin.dart')
        ..writeAsStringSync(unsorted);
      Directory('${temp.path}/apps').createSync();
      try {
        Link('${temp.path}/apps/linked').createSync(outside.path);
        Link('${temp.path}/apps/linked.dart').createSync(foreign.path);
      } on FileSystemException {
        markTestSkipped('this platform does not allow creating a link here');
        return;
      }
      expect(run().exitCode, 0);
      expect(run(['--report']).exitCode, 0);
      expect(foreign.readAsStringSync(), unsorted);
    });

    test('report keeps excluded and filtered importers in its graph', () {
      configure('''
  include_files: [/scripts/]
  ignored_files: [/scripts/]
''');
      at('lib/src/used.dart', 'class Used {}\n');
      final importer = at('scripts/start.dart',
          "import 'package:demo/src/used.dart';\nvoid main() {}\n");
      final result = run(['--report', '--format=json', 'lib/']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final report = jsonDecode(result.stdout as String) as Map;
      expect(report['unreachable'], isEmpty);
      expect((report['files'] as List).map((f) => f['path']),
          ['lib/src/used.dart']);
      expect(importer.readAsStringSync(),
          "import 'package:demo/src/used.dart';\nvoid main() {}\n");
    });

    test('report resolves a package include_files brings in (#33)', () {
      configure('  include_files: [^/apps/]\n');
      File('${temp.path}/apps/mobile/pubspec.yaml')
        ..createSync(recursive: true)
        ..writeAsStringSync('name: mobile\n');
      at('apps/mobile/lib/main.dart',
          "import 'package:mobile/src/a.dart';\nvoid main() {}\n");
      at('apps/mobile/lib/src/a.dart', "import 'package:mobile/src/b.dart';\n");
      at('apps/mobile/lib/src/b.dart', "import 'package:mobile/src/a.dart';\n");
      at('apps/mobile/lib/src/dead.dart', 'class Dead {}\n');

      final result = run(['--report', '--format=json']);

      final report = jsonDecode(result.stdout as String) as Map;
      expect(report['cycles'], [
        ['apps/mobile/lib/src/a.dart', 'apps/mobile/lib/src/b.dart'],
      ]);
      expect(report['unreachable'], ['apps/mobile/lib/src/dead.dart']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    });

    test('a package nested in a walked folder is in the graph (#147)', () {
      File('${temp.path}/src/server/pubspec.yaml')
        ..createSync(recursive: true)
        ..writeAsStringSync('name: server\n');
      at('src/server/lib/server.dart', "export 'src/handler.dart';\n");
      at('src/server/lib/src/handler.dart',
          "import 'package:server/server.dart';\nclass Handler {}\n");
      final main = at('src/server/bin/main.dart',
          "import 'package:server/src/handler.dart';\nvoid main() {}\n");

      final report =
          jsonDecode(run(['--report', '--format=json']).stdout as String)
              as Map;
      expect(report['cycles'], [
        ['src/server/lib/server.dart', 'src/server/lib/src/handler.dart'],
      ]);

      expect(
          run([
            '--move',
            'src/server/lib/src/handler.dart',
            'src/server/lib/src/http/handler.dart',
          ]).exitCode,
          0);
      expect(main.readAsStringSync(),
          contains("import 'package:server/src/http/handler.dart';\n"));
    });
  });

  group('workspace members (#79)', () {
    File at(String path, [String content = unsorted]) =>
        File('${temp.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
    // Sorted as a package of its own, `package:demo/` is another package.
    final asPackage =
        sorted.replaceFirst('// Project imports:', '// Package imports:');

    test('a member outside packages/ is sorted once, as its own package', () {
      const deps = 'dependencies:\n  b: any\n  a: any\n';
      final mobile = at('apps/mobile/lib/a.dart');
      final core = at('packages/core/lib/a.dart');
      final pubspec = at('apps/mobile/pubspec.yaml', 'name: mobile\n$deps');
      at('packages/core/pubspec.yaml', 'name: core\n');
      libFile('main.dart').writeAsStringSync(unsorted);

      // Also under packages/, and also matched by include_files: one file.
      for (final include in ['', '  include_files: [^/apps/mobile/]\n']) {
        at('pubspec.yaml', '''
name: demo
workspace:
  - apps/mobile
  - ./packages/core/
tidy_imports:
  sort_pubspec: true
$include''');
        for (final file in [mobile, core]) {
          file.writeAsStringSync(unsorted);
        }

        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, contains('Sorting 3 dart files'));
        expect(mobile.readAsStringSync(), asPackage);
        expect(core.readAsStringSync(), asPackage);
        expect(pubspec.readAsStringSync(),
            'name: mobile\ndependencies:\n  a: any\n  b: any\n');
      }
    });

    test('a folder no entry starts in is not walked (#103)', () {
      final mobile = at('apps/mobile/lib/a.dart');
      at('apps/mobile/pubspec.yaml', 'name: mobile\n');
      at('pubspec.yaml', 'name: demo\nworkspace:\n  - apps/mobile\n  - .\n');
      final locked = Directory('${temp.path}/db-data')..createSync();
      Process.runSync('chmod', ['000', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));

      for (final args in [
        <String>[],
        ['--report', '--format=json'],
      ]) {
        final result = run(args);

        expect(result.exitCode, 0, reason: '$args ${result.stderr}');
        expect(result.stderr, isNot(contains('could not list')));
      }
      expect(mobile.readAsStringSync(), asPackage);
    },
        // Windows has no chmod, and root lists a 000 directory anyway.
        skip: Platform.isWindows ||
            Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

    test('`*` is read; what names no package in the project is left out', () {
      final outside = Directory.systemTemp.createTempSync('tidy_workspace_');
      addTearDown(() => outside.deleteSync(recursive: true));
      File('${outside.path}/app/pubspec.yaml')
        ..createSync(recursive: true)
        ..writeAsStringSync('name: app\n');
      final foreign = File('${outside.path}/app/lib/a.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync(unsorted);
      try {
        Link('${temp.path}/linked').createSync(outside.path);
      } on FileSystemException {
        // Windows without developer mode: the entry is then simply missing.
      }
      final sibling = outside.path.split(Platform.pathSeparator).last;
      at('pubspec.yaml', '''
name: demo
workspace:
  - apps/*
  - ../$sibling/app
  - linked/app
  - missing
''');
      at('apps/mobile/pubspec.yaml', 'name: mobile\n');
      at('apps/web/pubspec.yaml', 'name: web\n');
      final members = [at('apps/mobile/lib/a.dart'), at('apps/web/lib/a.dart')];
      // A directory with no pubspec is no package, glob or not.
      final loose = at('apps/notes/a.dart');

      final result = run();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stderr, isEmpty);
      for (final file in members) {
        expect(file.readAsStringSync(), asPackage, reason: file.path);
      }
      expect(loose.readAsStringSync(), unsorted);
      expect(foreign.readAsStringSync(), unsorted);

      final report = run(['--report', '--format=json']);
      expect(report.exitCode, 0, reason: '${report.stderr}');
      expect(
        ((jsonDecode(report.stdout as String) as Map)['files'] as List)
            .map((f) => f['path']),
        unorderedEquals(['apps/mobile/lib/a.dart', 'apps/web/lib/a.dart']),
      );
    });

    test('report resolves members, even one under a folder it reads', () {
      at('pubspec.yaml',
          'name: demo\nworkspace:\n  - apps/mobile\n  - example\n');
      at('apps/mobile/pubspec.yaml', 'name: mobile\n');
      at('apps/mobile/lib/main.dart',
          "import 'package:mobile/src/a.dart';\nvoid main() {}\n");
      at('apps/mobile/lib/src/a.dart', "import 'package:mobile/src/b.dart';\n");
      at('apps/mobile/lib/src/b.dart', "import 'package:mobile/src/a.dart';\n");
      at('apps/mobile/lib/src/dead.dart', 'class Dead {}\n');
      // Not a member, an `example/` app would be an entry point whole.
      at('example/pubspec.yaml', 'name: demo_example\n');
      at('example/lib/main.dart',
          "import 'package:demo_example/src/used.dart';\nvoid main() {}\n");
      at('example/lib/src/used.dart', 'class Used {}\n');
      at('example/lib/src/dead.dart', 'class Dead {}\n');

      final result = run(['--report', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final report = jsonDecode(result.stdout as String) as Map;
      expect(report['cycles'], [
        ['apps/mobile/lib/src/a.dart', 'apps/mobile/lib/src/b.dart'],
      ]);
      expect(report['unreachable'], [
        'apps/mobile/lib/src/dead.dart',
        'example/lib/src/dead.dart',
      ]);
    });

    test('a sub-package is walked as a run inside it walks it (#152)', () {
      const deps = 'dependencies:\n  b: any\n  a: any\n';
      at('pubspec.yaml', '''
name: demo
workspace:
  - apps/mobile
  - packages/core/example/app
tidy_imports:
  sort_pubspec: true
''');
      at('packages/core/pubspec.yaml', 'name: core\n');
      at('apps/mobile/pubspec.yaml', 'name: mobile\n');
      final example =
          at('packages/core/example/pubspec.yaml', 'name: example\n$deps');
      // A member in a folder its package leaves alone is a package itself.
      at('packages/core/example/app/pubspec.yaml', 'name: app\n');
      final walked = [
        for (final dir in ['packages/core', 'apps/mobile'])
          at('$dir/lib/a.dart'),
        at('packages/core/example/app/test/a_test.dart'),
      ];
      final left = [
        for (final dir in [
          'packages/core',
          'apps/mobile',
          'packages/core/example/app',
        ])
          for (final path in [
            'a.dart',
            'tool/gen.dart',
            'web/main.dart',
            'example/lib/main.dart',
            'benchmark/b.dart',
            'hook/build.dart',
          ])
            at('$dir/$path'),
      ];

      final result = run();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Sorting 3 dart files'));
      for (final file in walked) {
        expect(file.readAsStringSync(), asPackage, reason: file.path);
      }
      for (final file in left) {
        expect(file.readAsStringSync(), unsorted, reason: file.path);
      }
      expect(example.readAsStringSync(), 'name: example\n$deps');

      // Inside each package, the way melos runs it: the same files.
      for (final dir in ['packages/core', 'apps/mobile']) {
        final inside = Process.runSync(
          Platform.resolvedExecutable,
          [cli, '--dry-run'],
          workingDirectory: '${temp.path}/$dir',
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(inside.exitCode, 0, reason: '${inside.stderr}');
        expect(inside.stdout, contains('Checking 1 dart file'), reason: dir);
      }

      // The report still reads them: an importer is one wherever it sits.
      at('packages/core/lib/src/used.dart', 'class Used {}\n');
      at('packages/core/lib/src/dead.dart', 'class Dead {}\n');
      at('packages/core/tool/gen.dart',
          "import 'package:core/src/used.dart';\n");
      final report = run(['--report', '--format=json']);
      expect(report.exitCode, 0, reason: '${report.stderr}');
      expect((jsonDecode(report.stdout as String) as Map)['unreachable'],
          ['packages/core/lib/src/dead.dart']);
    });
  });

  test('--test-imports splits project test doubles out', () {
    final file = libFile('main.dart')
      ..writeAsStringSync("import 'fake_repo.dart';\n"
          "import 'package:demo/z.dart';\n"
          '\n'
          'void main() {}\n');

    expect(run(['--test-imports']).exitCode, 0);
    expect(
      file.readAsStringSync(),
      '''
// Project imports:
import 'package:demo/z.dart';

// Test imports:
import 'fake_repo.dart';

void main() {}
''',
    );
  });

  test('--separate-relative-imports splits the project group', () {
    final file = libFile('main.dart')
      ..writeAsStringSync("import 'another_file.dart';\n"
          "import 'package:demo/z.dart';\n"
          '\n'
          'void main() {}\n');

    expect(run(['--separate-relative-imports']).exitCode, 0);
    expect(
      file.readAsStringSync(),
      '''
// Project imports:
import 'package:demo/z.dart';

import 'another_file.dart';

void main() {}
''',
    );
  });

  test('--sort-exports leaves no blank line below a barrel file', () {
    final file = libFile('barrel.dart')
      ..writeAsStringSync("export 'package:demo/z.dart';\n"
          "export 'package:demo/a.dart';\n");

    expect(run(['--sort-exports']).exitCode, 0);
    expect(
      file.readAsStringSync(),
      '''
// Project exports:
export 'package:demo/a.dart';
export 'package:demo/z.dart';
''',
    );

    // A second pass must find nothing left to do (issue #6).
    expect(run(['--sort-exports', '--exit-if-changed']).exitCode, 0);
  });

  test('a positional pattern with no .dart suffix still filters', () {
    Directory('${temp.path}/lib/sub').createSync(recursive: true);
    final outside = libFile('main.dart')..writeAsStringSync(unsorted);
    final inside = File('${temp.path}/lib/sub/nested.dart')
      ..writeAsStringSync(unsorted);

    // Forward slashes, on every platform: the pattern is matched against a
    // path normalised to `/`, so this works on Windows too.
    expect(run(['lib/sub/']).exitCode, 0);

    expect(inside.readAsStringSync(), sorted);
    expect(
      outside.readAsStringSync(),
      unsorted,
      reason: 'a filtered run must not touch files outside the pattern',
    );
  });

  test('never walks into hidden directories or a package build/', () {
    // A sub-package's `.dart_tool/` and `build/` hold generated Dart, and a
    // Flutter app's `.plugin_symlinks/` lead into the pub cache. None of it is
    // the project's to rewrite. `lib/src/build/` is ordinary source.
    final hidden = File(
      '${temp.path}/packages/app/.dart_tool/build/entrypoint/build.dart',
    )
      ..createSync(recursive: true)
      ..writeAsStringSync(unsorted);
    final output = File('${temp.path}/packages/app/build/gen/x.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(unsorted);
    File('${temp.path}/packages/app/pubspec.yaml')
        .writeAsStringSync('name: app\n');
    final source = File('${temp.path}/lib/src/build/y.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(unsorted);

    expect(run().exitCode, 0);

    expect(hidden.readAsStringSync(), unsorted);
    expect(output.readAsStringSync(), unsorted);
    expect(source.readAsStringSync(), sorted);
  });

  test('never follows a link out of the project', () {
    final outside = Directory.systemTemp.createTempSync('tidy_imports_link_');
    addTearDown(() => outside.deleteSync(recursive: true));
    final foreign = File('${outside.path}/plugin.dart')
      ..writeAsStringSync(unsorted);

    try {
      Link('${temp.path}/lib/plugin').createSync(outside.path);
    } on FileSystemException {
      // Windows only lets an elevated or developer-mode shell make a link.
      markTestSkipped('this platform does not allow creating a link here');
      return;
    }

    expect(run().exitCode, 0);
    expect(foreign.readAsStringSync(), unsorted);
  });

  test('never walks a linked standard directory (#69)', () {
    final outside = Directory.systemTemp.createTempSync('tidy_imports_link_');
    addTearDown(() => outside.deleteSync(recursive: true));
    final foreign = File('${outside.path}/plugin.dart')
      ..writeAsStringSync(unsorted);

    try {
      Link('${temp.path}/packages').createSync(outside.path);
    } on FileSystemException {
      markTestSkipped('this platform does not allow creating a link here');
      return;
    }

    expect(run().exitCode, 0);
    expect(foreign.readAsStringSync(), unsorted);
  });

  test('--sort-pubspec never writes through a linked pubspec.yaml', () {
    final outside = Directory.systemTemp.createTempSync('tidy_imports_link_');
    addTearDown(() => outside.deleteSync(recursive: true));
    const deps = 'name: other\ndependencies:\n  b: any\n  a: any\n';
    final foreign = File('${outside.path}/pubspec.yaml')
      ..writeAsStringSync(deps);
    File('${temp.path}/packages/linked/lib/a.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('void a() {}\n');

    try {
      Link('${temp.path}/packages/linked/pubspec.yaml')
          .createSync(foreign.path);
    } on FileSystemException {
      markTestSkipped('this platform does not allow creating a link here');
      return;
    }

    // A folder whose pubspec is a link is no package, as the walk says.
    final result = run(['--sort-pubspec']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, isNot(contains('packages/linked/pubspec.yaml')));
    expect(foreign.readAsStringSync(), deps);

    // The root's own pubspec is read through a link, never written.
    File('${temp.path}/pubspec.yaml').deleteSync();
    Link('${temp.path}/pubspec.yaml').createSync(foreign.path);
    final root = run(['--sort-pubspec']);
    expect(root.exitCode, 1);
    expect(root.stderr, contains('could not write pubspec.yaml: it is a link'));
    expect(foreign.readAsStringSync(), deps);
  });

  test('reports an invalid ignored_files pattern instead of crashing', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  ignored_files:
    - lib/[a-z.dart
''');
    libFile('main.dart').writeAsStringSync(unsorted);

    final result = run();

    expect(result.exitCode, 1);
    expect(result.stderr, contains('invalid ignored_files entry'));
    expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
  });

  test(
      'a malformed report_roots or forbidden_imports regex stops every mode '
      '(#153)', () {
    final main = libFile('main.dart')..writeAsStringSync(unsorted);
    for (final (key, message) in [
      ('report_roots:\n    - "(bootstrap"', 'invalid report_roots entry'),
      (
        'forbidden_imports:\n    - from: "[domain"\n      to: /data/',
        'invalid forbidden_imports pattern'
      ),
    ]) {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\ntidy_imports:\n  $key\n');
      for (final mode in [
        <String>[],
        ['--doctor'],
        ['--report']
      ]) {
        final result = run(mode);

        expect(result.exitCode, 1, reason: '$mode $key');
        expect(result.stderr, contains(message), reason: '$mode $key');
        expect(main.readAsStringSync(), unsorted, reason: '$mode $key');
      }
    }
  });

  test('--no-emojis overrides emojis: true in the config', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  emojis: true
''');
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    expect(run(['--no-emojis']).exitCode, 0);
    expect(file.readAsStringSync(), sorted);
  });

  test('a config flag still applies when nothing is passed', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  emojis: true
''');
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    expect(run().exitCode, 0);
    expect(file.readAsStringSync(), contains('// 🎯 Dart imports:'));
  });

  test('--comments overrides comments: false in the config', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  comments: false
''');
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    expect(run(['--comments']).exitCode, 0);
    expect(file.readAsStringSync(), sorted);
  });

  test('--no-comments still works as the negated form', () {
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    expect(run(['--no-comments']).exitCode, 0);
    expect(file.readAsStringSync(), isNot(contains('// Dart imports:')));
    expect(file.readAsStringSync(), contains("import 'dart:io';"));
  });

  test('--remove-duplicates folds repeated imports and reports the count', () {
    final file = libFile('main.dart')
      ..writeAsStringSync("import 'package:demo/z.dart';\n"
          "import 'dart:io';\n"
          "import 'package:demo/z.dart';\n"
          '\n'
          'void main() {}\n');

    final result = run(['--remove-duplicates']);

    expect(result.exitCode, 0);
    expect(file.readAsStringSync(), sorted);
    expect(result.stdout, contains('dropped 1 duplicate import'));
  });

  test('duplicates are kept unless the flag is passed', () {
    const withDuplicate = "import 'dart:io';\n"
        "import 'dart:io';\n"
        '\n'
        'void main() {}\n';
    final file = libFile('main.dart')..writeAsStringSync(withDuplicate);

    expect(run().exitCode, 0);
    expect(
      file.readAsStringSync(),
      '''
// Dart imports:
import 'dart:io';
import 'dart:io';

void main() {}
''',
    );
  });

  test('--dry-run with --remove-duplicates writes nothing', () {
    const withDuplicate = "import 'dart:io';\n"
        "import 'dart:io';\n"
        '\n'
        'void main() {}\n';
    final file = libFile('main.dart')..writeAsStringSync(withDuplicate);

    final result = run(['--dry-run', '--remove-duplicates']);

    expect(result.exitCode, 0);
    expect(file.readAsStringSync(), withDuplicate);
    expect(result.stdout, contains('found 1 duplicate import'));
  });

  test('--flat emits one alphabetical run, flutter included', () {
    final file = libFile('main.dart')
      ..writeAsStringSync("import 'package:flutter/material.dart';\n"
          "import 'package:args/args.dart';\n"
          "import 'dart:io';\n"
          '\n'
          'void main() {}\n');

    expect(run(['--flat']).exitCode, 0);
    expect(
      file.readAsStringSync(),
      '''
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter/material.dart';

void main() {}
''',
    );
  });

  test('--flat output is what dart format would already have written', () {
    final file = libFile('main.dart')
      ..writeAsStringSync("import 'package:args/args.dart';\n"
          "import 'dart:io';\n"
          "import 'helper.dart';\n"
          '\n'
          'void main() {}\n');

    expect(run(['--flat']).exitCode, 0);
    final flat = file.readAsStringSync();

    final formatted = Process.runSync(
      Platform.resolvedExecutable,
      ['format', file.path],
      workingDirectory: temp.path,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );

    expect(formatted.exitCode, 0);
    expect(
      file.readAsStringSync(),
      flat,
      reason: 'dart format 3.13+ writes a blank line at each section '
          'boundary. Emitting none left the formatter adding them and the '
          'next --flat run taking them away, forever (issue #1)',
    );
  });

  test('--relative-imports rewrites own-package uris under lib/', () {
    Directory('${temp.path}/lib/src').createSync(recursive: true);
    final file = File('${temp.path}/lib/src/a.dart')
      ..writeAsStringSync("import 'package:demo/src/b.dart';\n"
          '\n'
          'void main() {}\n');

    expect(run(['--relative-imports']).exitCode, 0);
    expect(file.readAsStringSync(), contains("import 'b.dart';"));
  });

  test('--relative-imports leaves files outside lib/ alone', () {
    Directory('${temp.path}/test').createSync(recursive: true);
    const original = "import 'package:demo/src/b.dart';\n"
        '\n'
        'void main() {}\n';
    final file = File('${temp.path}/test/a_test.dart')
      ..writeAsStringSync(original);

    expect(run(['--relative-imports']).exitCode, 0);
    expect(
      file.readAsStringSync(),
      contains("import 'package:demo/src/b.dart';"),
      reason: 'a test cannot reach lib/ with a relative uri',
    );
  });

  test('--package-imports rewrites relative uris under lib/', () {
    Directory('${temp.path}/lib/src/p2').createSync(recursive: true);
    final file = File('${temp.path}/lib/src/p2/bar.dart')
      ..writeAsStringSync("import '../foo.dart';\n\nvoid main() {}\n");

    expect(run(['--package-imports', '--no-comments']).exitCode, 0);
    expect(
      file.readAsStringSync(),
      "import 'package:demo/src/foo.dart';\n\nvoid main() {}\n",
    );
  });

  test('package_imports from the config is overridden by --relative-imports',
      () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  package_imports: true
''');
    final file = libFile('a.dart')
      ..writeAsStringSync(
        "import 'package:demo/src/b.dart';\n\nvoid main() {}\n",
      );

    final result = run(['--relative-imports', '--no-comments']);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(file.readAsStringSync(), startsWith("import 'src/b.dart';"));
  });

  test('rewrite_exports: false keeps exports, and the flag wins over it (#424)',
      () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  comments: false
  sort_exports: true
  package_imports: true
  rewrite_exports: false
''');
    final file = libFile('a.dart')
      ..writeAsStringSync("import 'src/b.dart';\n\nexport 'src/c.dart';\n");

    expect(run([]).exitCode, 0);
    const kept = "import 'package:demo/src/b.dart';\n\nexport 'src/c.dart';\n";
    expect(file.readAsStringSync(), kept);
    expect(run(['--exit-if-changed']).exitCode, 0);

    expect(run(['--rewrite-exports']).exitCode, 0);
    expect(
        file.readAsStringSync(), contains("export 'package:demo/src/c.dart';"));

    file.writeAsStringSync(kept);
    expect(
        run([
          '--ignore-config',
          '--package-imports',
          '--sort-exports',
          '--no-rewrite-exports',
          '--no-comments'
        ]).exitCode,
        0);
    expect(file.readAsStringSync(), kept);
  });

  test('--relative-imports with --package-imports is an error', () {
    libFile('a.dart').writeAsStringSync(unsorted);

    final result = run(['--relative-imports', '--package-imports']);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('opposite directions'));
    expect(libFile('a.dart').readAsStringSync(), unsorted);
  });

  test('--suggest-rules writes the rules the project keeps with --apply', () {
    for (final layer in ['data', 'domain']) {
      for (var i = 0; i < 3; i++) {
        libFile('$layer/f$i.dart')
          ..createSync(recursive: true)
          ..writeAsStringSync(layer == 'data'
              ? "import 'package:demo/domain/f$i.dart';\n"
              : 'class F$i {}\n');
      }
    }

    final shown = run(['--suggest-rules']);
    expect(shown.exitCode, 0, reason: '${shown.stderr}');
    expect(shown.stdout,
        contains('0 imports from 3 files in /domain/ to 3 files in /data/'));
    expect(
        File('${temp.path}/pubspec.yaml').readAsStringSync(), 'name: demo\n');

    expect(run(['--suggest-rules', '--apply']).exitCode, 0);
    expect(
      File('${temp.path}/pubspec.yaml').readAsStringSync(),
      "name: demo\n\ntidy_imports:\n  forbidden_imports:\n"
      "    - from: '/domain/'\n      to: '/data/'\n",
    );
    expect(run(['--suggest-rules']).stdout, contains('No rule to suggest'));
    expect(run(['--report']).stdout,
        contains('No import breaks a forbidden_imports rule'));
  });

  group('--doctor', () {
    void lints(List<String> rules) =>
        File('${temp.path}/analysis_options.yaml').writeAsStringSync(
          'linter:\n  rules:\n${rules.map((r) => '    - $r\n').join()}',
        );

    test('with no lint that reads imports, has nothing to change', () {
      lints(['avoid_print']);

      final result = run(['--doctor']);

      expect(result.exitCode, 0);
      expect(result.stdout, contains('Nothing to change'));
    });

    test('says which flag agrees with directives_ordering', () {
      lints(['directives_ordering']);
      libFile('a.dart').writeAsStringSync(unsorted);

      final result = run(['--doctor']);

      expect(result.exitCode, 0);
      expect(result.stdout, contains('flat: true'));
      expect(result.stdout, contains('--apply'));
      expect(
        libFile('a.dart').readAsStringSync(),
        unsorted,
        reason: '--doctor reads the configuration; it sorts nothing',
      );
      expect(
          File('${temp.path}/pubspec.yaml').readAsStringSync(), 'name: demo\n');
    });

    test('--apply writes the keys, and a second look finds nothing', () {
      lints(['directives_ordering', 'always_use_package_imports']);

      final applied = run(['--doctor', '--apply']);

      expect(applied.exitCode, 0, reason: '${applied.stderr}');
      expect(
        File('${temp.path}/pubspec.yaml').readAsStringSync(),
        'name: demo\n\ntidy_imports:\n'
        '  flat: true\n  sort_exports: true\n  package_imports: true\n'
        '  relative_imports: false\n',
      );

      final again = run(['--doctor', '--exit-if-changed']);
      expect(again.exitCode, 0, reason: '${again.stdout}');
      expect(again.stdout, contains('Nothing to change'));
    });

    test('--apply settles a config that asked for both rewrites', () {
      // The config reader applies neither of two opposite options, so the
      // doctor saw both off and suggested one — and --apply wrote it next to
      // the other, which was still on. Every later run was the same loop.
      lints(['always_use_package_imports']);
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  relative_imports: true
  package_imports: true
''');

      expect(run(['--doctor', '--apply']).exitCode, 0);

      final again = run(['--doctor', '--exit-if-changed']);
      expect(again.exitCode, 0, reason: '${again.stdout}${again.stderr}');
      expect(again.stdout, contains('Nothing to change'));
      expect(again.stderr, isNot(contains('both on')));
    });

    test('--apply edits a standalone tidy_imports.yaml when there is one', () {
      lints(['always_use_package_imports']);
      final standalone = File('${temp.path}/tidy_imports.yaml')
        ..writeAsStringSync('emojis: true\n');

      expect(run(['--doctor', '--apply']).exitCode, 0);

      expect(
        standalone.readAsStringSync(),
        'emojis: true\npackage_imports: true\nrelative_imports: false\n',
      );
      expect(
          File('${temp.path}/pubspec.yaml').readAsStringSync(), 'name: demo\n');
    });

    test('--apply never writes through a linked tidy_imports.yaml', () {
      lints(['directives_ordering']);
      final outside = Directory.systemTemp.createTempSync('tidy_imports_link_');
      addTearDown(() => outside.deleteSync(recursive: true));
      final target = File('${outside.path}/config.yaml')
        ..writeAsStringSync('emojis: false\n');
      try {
        Link('${temp.path}/tidy_imports.yaml').createSync(target.path);
      } on FileSystemException {
        markTestSkipped('this platform does not allow creating a link here');
        return;
      }

      final result = run(['--doctor', '--apply']);

      expect(result.exitCode, 1);
      expect(result.stderr,
          contains('could not write tidy_imports.yaml: it is a link'));
      expect(target.readAsStringSync(), 'emojis: false\n');
    });

    test('--apply fails when it cannot read the file it edits (#194)', () {
      lints(['directives_ordering']);
      final locked = File('${temp.path}/tidy_imports.yaml')
        ..writeAsStringSync('emojis: false\n');
      Process.runSync('chmod', ['000', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['644', locked.path]));
      try {
        locked.readAsStringSync();
        markTestSkipped('chmod 000 does not stop this user from reading');
        return;
      } on FileSystemException {
        // Unreadable, as the test needs.
      }

      final result = run(['--doctor', '--apply']);

      expect(result.exitCode, 1, reason: '${result.stderr}');
      expect(result.stderr, contains('could not read tidy_imports.yaml'));
    }, skip: Platform.isWindows ? 'chmod is POSIX' : false);

    test('--apply with --dry-run writes nothing', () {
      lints(['directives_ordering']);

      final result = run(['--doctor', '--apply', '--dry-run']);

      expect(result.exitCode, 0);
      expect(result.stdout, contains('Would write'));
      expect(
          File('${temp.path}/pubspec.yaml').readAsStringSync(), 'name: demo\n');
    });

    test('--exit-if-changed fails on a fight', () {
      lints(['directives_ordering']);

      final result = run(['--doctor', '--exit-if-changed']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('--exit-if-changed'));
    });

    test('--exit-if-changed fails on lints it could not read (#341)', () {
      File('${temp.path}/analysis_options.yaml').writeAsStringSync(
        'linter:\n  rules:\n    - directives_ordering\nbad: [\n',
      );

      final result = run(['--doctor', '--exit-if-changed']);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('not valid YAML'));
      expect(result.stdout, isNot(contains('is on')));
      expect(result.stdout, isNot(contains('Nothing to change')));
      expect(run(['--doctor']).exitCode, 0, reason: 'only the gate fails');

      // A file that includes itself is read once: every rule is known.
      File('${temp.path}/analysis_options.yaml').writeAsStringSync(
        'include: analysis_options.yaml\nlinter:\n  rules:\n    - avoid_print\n',
      );

      final looped = run(['--doctor', '--exit-if-changed']);

      expect(looped.exitCode, 0, reason: '${looped.stderr}');
      expect(looped.stdout, contains('includes itself'));
      expect(looped.stdout, contains('is on'));
      expect(looped.stdout, contains('Nothing to change'));
    });

    test('a blank-line fight follows the language version, not the SDK', () {
      // `dart format` at language 3.0 keeps imports tight, so blank_lines off
      // is no fight there, whatever SDK runs it (#43).
      lints(['avoid_print']);
      void pubspec(String sdk) =>
          File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
              'environment:\n  sdk: $sdk\ntidy_imports:\n  blank_lines: false\n');

      pubspec('^3.0.0');
      final old = run(['--doctor', '--exit-if-changed']);
      expect(old.exitCode, 0, reason: '${old.stdout}');

      pubspec("'>=3.13.0 <4.0.0'");
      expect(run(['--doctor', '--exit-if-changed']).exitCode, 1);

      pubspec("'<4.0.0 >=3.13.0'");
      expect(
        run(['--doctor', '--exit-if-changed']).exitCode,
        1,
        reason: 'the upper bound written first read as no version (#53)',
      );
    });

    test('--exit-if-changed passes on a suggestion alone', () {
      lints(['always_use_package_imports']);

      expect(run(['--doctor', '--exit-if-changed']).exitCode, 0);
    });

    test('two contradicting lints are a conflict --apply cannot settle', () {
      lints(['prefer_relative_imports', 'always_use_package_imports']);

      final result = run(['--doctor', '--apply', '--exit-if-changed']);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('contradict'));
      expect(
          File('${temp.path}/pubspec.yaml').readAsStringSync(), 'name: demo\n');
    });

    test('an include that does not resolve is reported, not fatal', () {
      File('${temp.path}/analysis_options.yaml').writeAsStringSync(
        'include: package:not_resolved/options.yaml\n',
      );

      final result = run(['--doctor']);

      expect(result.exitCode, 0);
      expect(result.stdout, contains('dart pub get'));
    });

    test('--apply without --doctor is an error', () {
      final result = run(['--apply']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('--doctor'));
    });

    test('--doctor with --ignore-config is an error, and writes nothing', () {
      // It would judge the defaults and --apply them over the real file.
      lints(['prefer_relative_imports']);
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  package_imports: true
''');

      final result = run(['--doctor', '--ignore-config', '--apply']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('--ignore-config'));
      expect(
        File('${temp.path}/pubspec.yaml').readAsStringSync(),
        contains('package_imports: true'),
      );
    });
  });

  group('--report', () {
    String out(List<String> args) => run(args).stdout as String;

    File at(String relative) =>
        File('${temp.path}/$relative')..parent.createSync(recursive: true);

    Object? unreachable() =>
        (jsonDecode(out(['--report', '--format=json'])) as Map)['unreachable'];

    void writeProject() {
      libFile('main.dart')
          .writeAsStringSync("import 'a.dart';\nvoid main() {}\n");
      libFile('a.dart').writeAsStringSync("import 'c.dart';\n");
      libFile('b.dart').writeAsStringSync("import 'a.dart';\n");
      libFile('c.dart').writeAsStringSync("import 'b.dart';\n");
      libFile('dead.dart').writeAsStringSync('class Dead {}\n');
      libFile('model.dart').writeAsStringSync("part 'model.g.dart';\n");
      libFile('model.g.dart').writeAsStringSync("part of 'model.dart';\n");
    }

    test('draws the cycle along edges that exist, not alphabetically', () {
      writeProject();

      final text = out(['--report']);

      // a imports c, c imports b, b imports a. Alphabetical order would have
      // claimed a → b, which no file declares.
      expect(text, contains('1 group of files that import each other'));
      expect(
        text,
        contains('lib/a.dart → lib/c.dart → lib/b.dart → lib/a.dart'),
      );
    });

    test('names the rest of a group the walk does not pass through', () {
      libFile('main.dart')
          .writeAsStringSync("import 'x.dart';\nvoid main() {}\n");
      libFile('x.dart')
          .writeAsStringSync("import 'y.dart';\nimport 'z.dart';\n");
      libFile('y.dart').writeAsStringSync("import 'x.dart';\n");
      libFile('z.dart').writeAsStringSync("import 'x.dart';\n");

      expect(
        out(['--report']),
        contains(
            'lib/x.dart → lib/y.dart → lib/x.dart  (+1 more in this group)'),
      );
    });

    test('an indented top-level main is an entry point (#189)', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      at('lib/src/tool.dart')
          .writeAsStringSync("import 'a.dart';\n\n  void main() {}\n");
      at('lib/src/a.dart').writeAsStringSync('class A {}\n');

      expect(out(['--report']), contains('0 findings'));
    });

    test('a main where a /* */ closes is an entry point (#201)', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      at('lib/src/tool.dart').writeAsStringSync(
          "import 'a.dart';\n\n/*\n * Entry point.\n */ void main() {}\n");
      at('lib/src/a.dart').writeAsStringSync('class A {}\n');

      expect(out(['--report']), contains('0 findings'));
    });

    test('names every file no entry point reaches, parts included', () {
      writeProject();

      final text = out(['--report']);

      // Nothing reaches dead.dart or model.dart, and model.g.dart is only
      // reached from model.dart — so all three are dead, and all three are
      // named: the list is what to delete, and a part goes with its owner.
      expect(text, contains('3 files no entry point reaches'));
      expect(text, contains('lib/dead.dart'));
      expect(text, contains('lib/model.dart'));
      expect(text, contains('lib/model.g.dart'));
    });

    test('spares a part whose owner is reachable', () {
      libFile('main.dart')
          .writeAsStringSync("import 'model.dart';\nvoid main() {}\n");
      libFile('model.dart').writeAsStringSync("part 'model.g.dart';\n");
      libFile('model.g.dart').writeAsStringSync("part of 'model.dart';\n");

      expect(out(['--report']), contains('0 findings'),
          reason: 'a part is referenced by the file that parts it');
    });

    test('an indented import is an edge too (#148)', () {
      libFile('main.dart')
          .writeAsStringSync("  import 'src/a.dart';\n\nvoid main() {}\n");
      at('lib/src/a.dart').writeAsStringSync('class A {}\n');

      expect(out(['--report']), contains('0 findings'));
    });

    test('sees through a dead barrel to what it exports', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      libFile('barrel.dart').writeAsStringSync("export 'inner.dart';\n");
      libFile('inner.dart').writeAsStringSync('class Inner {}\n');

      final text = out(['--report']);

      expect(text, contains('2 files no entry point reaches'));
      expect(text, contains('lib/barrel.dart'));
      expect(text, contains('lib/inner.dart'));
    });

    test('always prints the caveat under the list', () {
      writeProject();

      expect(out(['--report']), contains('read before deleting'));
    });

    test('spares lib/main.dart and flavour mains', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      libFile('main_dev.dart').writeAsStringSync('void main() {}\n');
      libFile('main_production.dart').writeAsStringSync('void main() {}\n');

      expect(unreachable(), isEmpty);
    });

    test('spares any lib/ file that declares main()', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      libFile('migrate.dart')
          .writeAsStringSync('Future<void> main() async {}\n');
      libFile('note.dart').writeAsStringSync('// void main() {}\nclass N {}\n');

      expect(unreachable(), ['lib/note.dart'],
          reason: 'a main() in a comment is not an entry point');
    });

    test('spares roots declared in report_roots', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\ntidy_imports:\n  report_roots:\n    - /lib/app/bootstrap\n',
      );
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      at('lib/app/bootstrap.dart').writeAsStringSync('void boot() {}\n');

      expect(out(['--report']), contains('0 findings'));
    });

    test('treats every non-src file of a library as public api', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n');
      libFile('demo.dart').writeAsStringSync("export 'src/impl.dart';\n");
      libFile('testing.dart').writeAsStringSync('class Testing {}\n');
      at('lib/src/impl.dart').writeAsStringSync('class Impl {}\n');
      at('lib/src/old.dart').writeAsStringSync('class Old {}\n');

      expect(unreachable(), ['lib/src/old.dart']);
    });

    test('an app (publish_to: none) reports a dead top-level file', () {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync("name: demo\npublish_to: 'none'\n");
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      libFile('old_screen.dart').writeAsStringSync('class Old {}\n');

      expect(out(['--report']), contains('lib/old_screen.dart'));
    });

    test('ignored_files narrows what is printed, not what is read', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\ntidy_imports:\n  ignored_files:\n    - \\.config\\.dart\$\n',
      );
      libFile('main.dart').writeAsStringSync(
          "import 'injection.config.dart';\nvoid main() {}\n");
      libFile('injection.config.dart')
          .writeAsStringSync("import 'package:demo/services/foo.dart';\n");
      at('lib/services/foo.dart').writeAsStringSync('class Foo {}\n');

      expect(out(['--report']), contains('0 findings'),
          reason: 'the ignored importer still keeps foo.dart alive');
    });

    test('a generated cycle can be hidden without losing its edges', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\ntidy_imports:\n  ignored_files:\n    - /lib/l10n/\n',
      );
      libFile('main.dart').writeAsStringSync(
          "import 'l10n/app_localizations.dart';\nvoid main() {}\n");
      at('lib/l10n/app_localizations.dart').writeAsStringSync(
          "import 'app_localizations_en.dart';\nimport 'strings.dart';\n");
      at('lib/l10n/app_localizations_en.dart')
          .writeAsStringSync("import 'app_localizations.dart';\n");
      at('lib/l10n/strings.dart').writeAsStringSync('class S {}\n');

      expect(out(['--report']), contains('0 findings'));
    });

    test(
        'a positional pattern narrows the report, and keeps a cycle that '
        'crosses it', () {
      libFile('main.dart').writeAsStringSync(
          "import 'features/y.dart';\nimport 'core/a.dart';\nvoid main() {}\n");
      at('lib/features/y.dart').writeAsStringSync('class Y {}\n');
      at('lib/features/z.dart').writeAsStringSync("import '../core/a.dart';\n");
      at('lib/core/a.dart').writeAsStringSync("import '../features/z.dart';\n");

      final text = out(['--report', 'lib/features/']);

      expect(text, contains('1 group of files that import each other'));
      expect(text, contains('Every file under lib/ is reachable'),
          reason: 'main.dart is outside the pattern but still in the graph, '
              'so y.dart is not dead');
    });

    test('--exit-if-changed fails when nothing is left in scope (#111)', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      at('tool/gen.dart').writeAsStringSync('void main() {}\n');

      final typo = run(['--report', '--exit-if-changed', 'lib/fetaures/']);
      expect(typo.exitCode, 1, reason: '${typo.stdout}');
      expect(typo.stderr, contains('no file in scope'));

      File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\ntidy_imports:\n  ignored_files:\n    - .\n',
      );
      expect(run(['--report', '--exit-if-changed']).exitCode, 1);

      // A file named on its own that the report leaves out is an answer, as
      // it is for the sort (#91).
      expect(
        run(['--report', '--exit-if-changed', 'tool/gen.dart']).exitCode,
        0,
      );
    });

    test('an importer under example/ keeps a lib/ file alive', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n');
      libFile('demo.dart').writeAsStringSync('class Demo {}\n');
      at('lib/src/only_example.dart').writeAsStringSync('class E {}\n');
      at('example/main.dart').writeAsStringSync(
          "import 'package:demo/src/only_example.dart';\nvoid main() {}\n");

      expect(out(['--report']), contains('0 findings'));
    });

    test('every target of a conditional import is an edge', () {
      libFile('main.dart').writeAsStringSync(
        "import 'stub.dart'\n"
        "    if (dart.library.io) 'io_impl.dart'\n"
        "    if (dart.library.html) 'web_impl.dart';\n"
        'void main() {}\n',
      );
      for (final name in ['stub', 'io_impl', 'web_impl']) {
        libFile('$name.dart').writeAsStringSync('class Impl {}\n');
      }

      expect(out(['--report']), contains('0 findings'));
    });

    test('the plugin registrant is neither sorted nor reported', () {
      File('${temp.path}/pubspec.lock')
          .writeAsStringSync('packages:\n  flutter:\n    version: "0.0.0"\n');
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      final registrant = libFile('generated_plugin_registrant.dart')
        ..writeAsStringSync("import 'dart:io';\nimport 'dart:async';\n");

      expect(out(['--report']), contains('0 findings'));
      expect(run(['--dry-run']).stdout, isNot(contains('registrant')));
      expect(registrant.readAsStringSync(), startsWith("import 'dart:io';"));
    });

    test('resolves package: uris of a sub-package under packages/', () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      at('packages/core/pubspec.yaml').writeAsStringSync('name: core\n');
      at('packages/core/lib/core.dart')
          .writeAsStringSync("export 'package:core/b.dart';\n");
      at('packages/core/lib/a.dart')
          .writeAsStringSync("import 'package:core/b.dart';\n");
      at('packages/core/lib/b.dart')
          .writeAsStringSync("import 'package:core/a.dart';\n");
      at('packages/core/lib/src/dead.dart').writeAsStringSync('class D {}\n');

      final text = out(['--report']);

      expect(text,
          contains('packages/core/lib/a.dart → packages/core/lib/b.dart'));
      expect(text, contains('packages/core/lib/src/dead.dart'));
    });

    test('a file with invalid utf-8 still takes its place in the graph', () {
      libFile('main.dart')
          .writeAsStringSync("import 'latin.dart';\nvoid main() {}\n");
      libFile('latin.dart').writeAsBytesSync(
          [...utf8.encode('// caf'), 0xE9, ...utf8.encode('\nclass L {}\n')]);

      final result = run(['--report']);

      expect(result.stderr, isNot(contains('Unhandled')));
      expect(result.stdout, contains('0 findings'));
    });

    test('says so when there is nothing to read', () {
      Directory('${temp.path}/lib').deleteSync(recursive: true);

      final result = run(['--report']);

      expect(result.exitCode, 0);
      expect(result.stdout, contains('nothing to report'));
      expect(run(['--report', '--exit-if-changed']).exitCode, 1,
          reason: 'a gate that inspected nothing must not pass');
    });

    test('writes nothing', () {
      const unsortedFile = "import 'package:demo/z.dart';\n"
          "import 'dart:io';\n"
          '\n'
          'void main() {}\n';
      final file = libFile('main.dart')..writeAsStringSync(unsortedFile);

      expect(run(['--report']).exitCode, 0);
      expect(file.readAsStringSync(), unsortedFile);
    });

    test('with --exit-if-changed it fails on a finding and says why', () {
      writeProject();

      final result = run(['--report', '--exit-if-changed']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('Failing because --exit-if-changed'));
    });

    test('with --exit-if-changed a clean project passes', () {
      libFile('main.dart').writeAsStringSync("import 'a.dart';\n");
      libFile('a.dart').writeAsStringSync('class A {}\n');

      expect(run(['--report', '--exit-if-changed']).exitCode, 0);
    });

    test('names a file that lives in another feature, with its --move (#139)',
        () {
      void config(String shared) =>
          File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
              'tidy_imports:\n'
              '  feature_depth: 2\n'
              '$shared'
              '  forbidden_imports:\n'
              '    - {from: /checkout/, to: json}\n');
      config('  shared_folder: lib/core/\n');
      libFile('main.dart')
          .writeAsStringSync("import 'features/auth/auth.dart';\n"
              "import 'features/cart/cart_page.dart';\n"
              "import 'features/checkout/pay.dart';\n"
              "import 'features/home/page.dart';\n"
              'void main() {}\n');
      // One other feature per file: a file that imports two composes them,
      // and says nothing about where they belong (#287).
      at('lib/features/checkout/pay.dart')
          .writeAsStringSync("import '../cart/cart.g.dart';\n"
              "import '../cart/dto.dart';\n"
              "import '../cart/promo.dart';\n"
              "import 'sign_in.dart';\n"
              "import 'total.dart';\n");
      at('lib/features/checkout/sign_in.dart')
          .writeAsStringSync("import '../auth/auth.dart';\n");
      at('lib/features/checkout/total.dart')
          .writeAsStringSync("import '../home/price.dart';\n");
      // Only checkout uses it: it belongs there.
      at('lib/features/cart/promo.dart').writeAsStringSync('class Promo {}\n');
      // Only checkout uses it too, but there it would import json.dart, which
      // a rule forbids checkout to.
      at('lib/features/cart/dto.dart')
          .writeAsStringSync("import '../../core/json.dart';\n");
      at('lib/core/json.dart').writeAsStringSync('class Json {}\n');
      at('lib/features/cart/cart.g.dart').writeAsStringSync(
          '// GENERATED CODE - DO NOT MODIFY BY HAND\nclass Gen {}\n');
      at('lib/features/cart/cart_page.dart')
          .writeAsStringSync("import '../home/price.dart';\n");
      // Three features use it: shared code.
      at('lib/features/home/price.dart').writeAsStringSync('class Price {}\n');
      at('lib/features/home/page.dart')
          .writeAsStringSync("import 'price.dart';\n");
      // A barrel is imported from outside by design.
      at('lib/features/auth/auth.dart').writeAsStringSync(
          "// The auth API.\nlibrary;\n\nexport 'login.dart';\n");
      at('lib/features/auth/login.dart').writeAsStringSync('class Login {}\n');
      // A test is not a feature.
      at('test/promo_test.dart').writeAsStringSync(
          "import 'package:demo/features/cart/promo.dart';\n");

      final text = run(['--report', '--exit-if-changed']);

      expect(text.exitCode, 0, reason: '${text.stdout}${text.stderr}');
      expect(
        text.stdout,
        contains("┃  ! 2 files live in another feature's code:\n"
            '┃     lib/features/cart/promo.dart   only checkout uses it\n'
            '┃       dart run tidy_imports --move lib/features/cart/promo.dart '
            'lib/features/checkout/promo.dart\n'
            '┃     lib/features/home/price.dart   cart, checkout and home use '
            'it\n'
            '┃       dart run tidy_imports --move lib/features/home/price.dart '
            'lib/core/price.dart\n'),
      );
      expect(text.stdout, contains('0 findings, 2 warnings'));

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect(json['misplaced'], [
        {
          'path': 'lib/features/cart/promo.dart',
          'rule': 'elsewhere',
          'suggestedPath': 'lib/features/checkout/promo.dart',
          'importers': ['lib/features/checkout/pay.dart'],
        },
        {
          'path': 'lib/features/home/price.dart',
          'rule': 'shared',
          'suggestedPath': 'lib/core/price.dart',
          'importers': [
            'lib/features/cart/cart_page.dart',
            'lib/features/checkout/total.dart',
            'lib/features/home/page.dart',
          ],
        },
      ]);

      final sarif = jsonDecode(out(['--report', '--format=sarif']));
      final results = sarif['runs'][0]['results'] as List;
      expect([for (final r in results) r['ruleId']],
          ['misplaced-file', 'misplaced-file']);
      expect(results.first['message']['text'], contains('only checkout'));

      config('');
      final named = out(['--report']);

      expect(named, contains('lib/features/home/price.dart   cart, checkout'));
      expect(named, isNot(contains('--move lib/features/home/price.dart')));
    });

    test('a --move to a path that is taken is not suggested (#246)', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n'
          '  shared_folder: lib/core\n');
      libFile('main.dart').writeAsStringSync("import 'features/a/a.dart';\n"
          "import 'features/b/b.dart';\n"
          'void main() {}\n');
      at('lib/features/a/a.dart').writeAsStringSync(
          "import '../c/promo.dart';\nimport '../c/price.dart';\n"
          "import 'a2.dart';\n");
      at('lib/features/a/a2.dart')
          .writeAsStringSync("import '../d/price.dart';\n");
      at('lib/features/b/b.dart')
          .writeAsStringSync("import '../c/price.dart';\nimport 'b2.dart';\n");
      at('lib/features/b/b2.dart')
          .writeAsStringSync("import '../d/price.dart';\n");
      // Only a uses it, and a has a promo.dart of its own.
      at('lib/features/c/promo.dart').writeAsStringSync('class Promo {}\n');
      at('lib/features/a/promo.dart').writeAsStringSync('class Mine {}\n');
      // Two shared files with one name: lib/core/price.dart takes the first.
      at('lib/features/c/price.dart').writeAsStringSync('class Price {}\n');
      at('lib/features/d/price.dart').writeAsStringSync('class Price2 {}\n');

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect({
        for (final file in json['misplaced'] as List)
          file['path']: file['suggestedPath'],
      }, {
        'lib/features/c/price.dart': 'lib/core/price.dart',
        'lib/features/c/promo.dart': null,
        'lib/features/d/price.dart': null,
      });
    });

    test('two features that import each other get no --move each way (#254)',
        () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n');
      libFile('main.dart').writeAsStringSync(
          "import 'features/home/home_page.dart';\nvoid main() {}\n");
      at('lib/features/home/home_page.dart').writeAsStringSync(
          "import '../cart/cart_page.dart';\nimport 'login_link.dart';\n");
      at('lib/features/home/login_link.dart')
          .writeAsStringSync("import '../auth/login_page.dart';\n");
      // Each is the other's only user: the cycle is the finding, not a move.
      at('lib/features/cart/cart_page.dart')
          .writeAsStringSync("import '../home/home_page.dart';\n");
      at('lib/features/auth/login_page.dart')
          .writeAsStringSync('class LoginPage {}\n');

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect(json['cycles'], hasLength(1));
      // One import each way: the first by name is the cut (#307).
      expect(json['cuts'], [
        {
          'from': 'lib/features/cart',
          'to': 'lib/features/home',
          'directives': [
            {'path': 'lib/features/cart/cart_page.dart', 'line': 1},
          ],
        },
      ]);
      expect(
          out(['--report']),
          contains('\n┃     cheapest cut: lib/features/cart → '
              'lib/features/home (1 import, against 1 the other way)\n'
              '┃       lib/features/cart/cart_page.dart:1\n'));
      expect([
        for (final file in json['misplaced'] as List) file['path'],
      ], [
        'lib/features/auth/login_page.dart'
      ]);
    });

    test('a --move never leaves the package the file is in (#286)', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: shop\n'
          'workspace:\n  - packages/core\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n'
          '  shared_folder: lib/core\n');
      libFile('main.dart').writeAsStringSync(
          "import 'features/cart/cart_page.dart';\nvoid main() {}\n");
      // The app uses the member's file: that is the member's API, not a
      // file of the app's cart feature.
      at('lib/features/cart/cart_page.dart').writeAsStringSync(
          "import 'package:shop_core/src/cart/cart.dart';\n");
      at('packages/core/pubspec.yaml')
          .writeAsStringSync('name: shop_core\nresolution: workspace\n');
      at('packages/core/lib/shop_core.dart')
          .writeAsStringSync("export 'src/cart/cart.dart';\n"
              "export 'src/pay/pay.dart';\n");
      at('packages/core/lib/src/cart/cart.dart')
          .writeAsStringSync("import '../money/money.dart';\n");
      at('packages/core/lib/src/pay/pay.dart')
          .writeAsStringSync("import '../money/money.dart';\n");
      // Shared in the member, but lib/core is the app's.
      at('packages/core/lib/src/money/money.dart')
          .writeAsStringSync('class Money {}\n');

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect(json['misplaced'], [
        {
          'path': 'packages/core/lib/src/money/money.dart',
          'rule': 'shared',
          'suggestedPath': null,
          'importers': [
            'packages/core/lib/src/cart/cart.dart',
            'packages/core/lib/src/pay/pay.dart',
          ],
        },
      ]);
    });

    test('a router or a DI file does not make a file misplaced (#287)', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n'
          '  shared_folder: lib/shared\n');
      libFile('main.dart').writeAsStringSync(
          "import 'app/router.dart';\nimport 'core/di.dart';\nvoid main() {}\n");
      // Each imports pages or services of two features or more.
      at('lib/app/router.dart')
          .writeAsStringSync("import '../features/auth/auth_service.dart';\n"
              "import '../features/cart/cart_page.dart';\n"
              "import '../features/home/home_page.dart';\n");
      at('lib/core/di.dart')
          .writeAsStringSync("import '../features/auth/auth_service.dart';\n"
              "import '../features/cart/cart_page.dart';\n");
      at('lib/features/auth/auth_service.dart')
          .writeAsStringSync('class AuthService {}\n');
      at('lib/features/cart/cart_page.dart')
          .writeAsStringSync('class CartPage {}\n');
      // A page that imports one other feature still places a file there.
      at('lib/features/home/home_page.dart')
          .writeAsStringSync("import '../cart/promo.dart';\n");
      at('lib/features/cart/promo.dart').writeAsStringSync('class Promo {}\n');
      // In the file's own feature, one that composes still keeps it there.
      at('lib/features/cart/cart_shell.dart')
          .writeAsStringSync("import '../auth/auth_service.dart';\n"
              "import '../home/home_page.dart';\n"
              "import 'badge.dart';\n");
      at('lib/features/checkout/pay.dart')
          .writeAsStringSync("import '../cart/badge.dart';\n");
      at('lib/features/cart/badge.dart').writeAsStringSync('class Badge {}\n');

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect(json['misplaced'], [
        {
          'path': 'lib/features/cart/promo.dart',
          'rule': 'elsewhere',
          'suggestedPath': 'lib/features/home/promo.dart',
          'importers': ['lib/features/home/home_page.dart'],
        },
      ]);
    });

    test('a router does not hide the one feature that uses a file (#318)', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n');
      libFile('main.dart')
          .writeAsStringSync("import 'app/router.dart';\nvoid main() {}\n");
      at('lib/app/router.dart')
          .writeAsStringSync("import '../features/cart/cart_page.dart';\n"
              "import '../features/home/cart_badge.dart';\n"
              "import '../features/home/home_page.dart';\n");
      at('lib/features/home/home_page.dart')
          .writeAsStringSync('class HomePage {}\n');
      at('lib/features/home/cart_badge.dart')
          .writeAsStringSync('class CartBadge {}\n');
      at('lib/features/cart/cart_page.dart')
          .writeAsStringSync("import '../home/cart_badge.dart';\n");

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect(json['misplaced'], [
        {
          'path': 'lib/features/home/cart_badge.dart',
          'rule': 'elsewhere',
          'suggestedPath': 'lib/features/cart/cart_badge.dart',
          'importers': [
            'lib/app/router.dart',
            'lib/features/cart/cart_page.dart',
          ],
        },
      ]);
      // The router is no reason given.
      expect(out(['--report']), contains('only cart uses it'));
    });

    test('the shared folder and another package are no features to compose',
        () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n'
          '  shared_folder: lib/core\n');
      libFile('main.dart').writeAsStringSync(
          "import 'features/home/home_page.dart';\nvoid main() {}\n");
      // One other feature, plus code every feature may use.
      at('lib/features/home/home_page.dart')
          .writeAsStringSync("import 'package:ui/src/a/a.dart';\n"
              "import 'package:ui/src/b/b.dart';\n"
              "import '../../core/theme.dart';\n"
              "import '../auth/login_page.dart';\n");
      at('lib/core/theme.dart').writeAsStringSync('class Theme {}\n');
      at('lib/features/auth/login_page.dart')
          .writeAsStringSync('class LoginPage {}\n');
      at('packages/ui/pubspec.yaml').writeAsStringSync('name: ui\n');
      at('packages/ui/lib/src/a/a.dart').writeAsStringSync('class A {}\n');
      at('packages/ui/lib/src/b/b.dart').writeAsStringSync('class B {}\n');

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect(json['misplaced'], [
        {
          'path': 'lib/features/auth/login_page.dart',
          'rule': 'elsewhere',
          'suggestedPath': 'lib/features/home/login_page.dart',
          'importers': ['lib/features/home/home_page.dart'],
        },
      ]);
    });

    test('a file is named with the parts --move takes along (#288, #319)', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  feature_depth: 2\n');
      libFile('main.dart').writeAsStringSync(
          "import 'features/checkout/pay.dart';\nvoid main() {}\n");
      at('lib/features/checkout/pay.dart')
          .writeAsStringSync("import '../cart/cart_item.dart';\n"
              "import '../cart/order.dart';\n"
              "import '../cart/promo.dart';\n");
      // build_runner writes the parts next to the model, the freezed one not
      // yet: --move takes both along.
      at('lib/features/cart/cart_item.dart')
          .writeAsStringSync("part 'cart_item.freezed.dart';\n"
              "part /* json */ 'cart_item.g.dart';\n"
              'class CartItem {}\n');
      at('lib/features/cart/cart_item.g.dart')
          .writeAsStringSync('// GENERATED CODE - DO NOT MODIFY BY HAND\n'
              "part of 'cart_item.dart';\n");
      // A part in another folder stays behind on a --move.
      at('lib/features/cart/order.dart')
          .writeAsStringSync("part 'gen/order.g.dart';\nclass Order {}\n");
      at('lib/features/cart/gen/order.g.dart')
          .writeAsStringSync("part of '../order.dart';\n");
      // A comment or a string that reads part owns nothing.
      at('lib/features/cart/promo.dart').writeAsStringSync(
          "// part 'promo.g.dart';\nconst p = \"part 'x.dart';\";\n");

      final json = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect([
        for (final file in json['misplaced'] as List) file['path'],
      ], [
        'lib/features/cart/cart_item.dart',
        'lib/features/cart/promo.dart',
      ]);
      expect((json['misplaced'] as List).first['suggestedPath'],
          'lib/features/checkout/cart_item.dart');

      // --move never writes a part over a file, so that move is no command.
      at('lib/features/checkout/cart_item.g.dart')
          .writeAsStringSync('class Stale {}\n');
      final taken = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;
      expect((taken['misplaced'] as List).first['path'],
          'lib/features/cart/cart_item.dart');
      expect((taken['misplaced'] as List).first['suggestedPath'], isNull);
    });

    group('forbidden_imports', () {
      void writeLayers({String to = '/data/'}) {
        File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  forbidden_imports:
    - from: /domain/
      to: $to
''');
        at('lib/domain/user.dart')
            .writeAsStringSync("import '../data/user_dto.dart';\n");
        at('lib/data/user_dto.dart').writeAsStringSync('class UserDto {}\n');
      }

      test('names a forbidden import, and fails --exit-if-changed on it', () {
        writeLayers();

        final result = run(['--report', '--exit-if-changed']);

        expect(result.exitCode, 1, reason: '${result.stdout}');
        expect(
          result.stdout,
          contains('1 import breaks a forbidden_imports rule:'),
        );
        expect(
          result.stdout,
          contains('lib/domain/user.dart → lib/data/user_dto.dart'),
        );
        expect(result.stdout, contains('1 finding'));
      });

      test('says so when every rule holds', () {
        writeLayers(to: '/presentation/');

        final result = run(['--report', '--exit-if-changed']);

        expect(result.exitCode, 0, reason: '${result.stdout}');
        expect(
          result.stdout,
          contains('No import breaks a forbidden_imports rule'),
        );
      });

      test('is a JSON field and a red edge', () {
        writeLayers();

        final report = jsonDecode(out(['--report', '--format=json'])) as Map;
        expect(report['forbidden'], [
          {'from': 'lib/domain/user.dart', 'to': 'lib/data/user_dto.dart'},
        ]);
        expect(
          out(['--report', '--format=mermaid']),
          contains('linkStyle 0 stroke:#d33'),
        );
      });

      test('an invalid pattern is an error line', () {
        writeLayers(to: '"(data"');

        final result = run(['--report']);

        expect(result.exitCode, 1);
        expect(result.stderr, contains('invalid forbidden_imports pattern'));
        expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
      });
    });

    group('files no test reaches (#306)', () {
      test('are listed and counted per feature, and never fail the run', () {
        at('lib/main.dart').writeAsStringSync(
            "import 'auth/login.dart';\nimport 'cart/cart.dart';\n"
            'void main() {}\n');
        at('lib/auth/login.dart')
            .writeAsStringSync("import '../core/api.dart';\n");
        at('lib/core/api.dart').writeAsStringSync("part 'api_part.dart';\n");
        at('lib/core/api_part.dart').writeAsStringSync("part of 'api.dart';\n");
        at('lib/cart/cart.dart').writeAsStringSync("part 'cart.g.dart';\n");
        at('lib/cart/cart.g.dart').writeAsStringSync(
            "// GENERATED CODE - DO NOT MODIFY BY HAND\npart of 'cart.dart';\n");
        // Through a helper, and through the part of what it reaches.
        at('test/login_test.dart')
            .writeAsStringSync("import 'helper.dart';\nvoid main() {}\n");
        at('test/helper.dart')
            .writeAsStringSync("import 'package:demo/auth/login.dart';\n");
        // A tool is not a test.
        at('tool/x.dart').writeAsStringSync(
            "import 'package:demo/cart/cart.dart';\nvoid main() {}\n");

        final result = run(['--report', '--exit-if-changed']);
        final text = result.stdout as String;

        expect(result.exitCode, 0, reason: text);
        expect(
            text,
            contains('┃  2 files no test reaches:\n'
                '┃     lib/cart/cart.dart\n'
                '┃     lib/main.dart\n'
                '┃     (a file a test reaches may still be untested'));
        expect(text, matches(RegExp(r'lib/cart .*untested   1\n')));
        expect(text, matches(RegExp(r'lib/core .*untested   0\n')));
        expect(out(['--map']), contains(' · 2 files no test reaches. Run'));

        final cart = out(['--report', 'lib/cart/']);
        expect(cart, contains('1 file no test reaches:'));
        expect(out(['--report', 'lib/core/']),
            contains('0 files no test reaches'));

        File('${temp.path}/tidy_imports.yaml')
            .writeAsStringSync('ignored_files:\n  - /lib/cart/\n');
        final json = jsonDecode(out(['--report', '--format=json'])) as Map;
        expect(json['untested'], ['lib/main.dart']);
        expect(out(['--map']), contains(' · 1 file no test reaches. Run'));
      });

      test('integration_test/ and a sub-package\'s tests count', () {
        libFile('main.dart').writeAsStringSync('void main() {}\n');
        at('integration_test/app_test.dart').writeAsStringSync(
            "import 'package:demo/main.dart' as app;\nvoid main() {}\n");
        at('packages/core/pubspec.yaml').writeAsStringSync('name: core\n');
        at('packages/core/lib/a.dart').writeAsStringSync('class A {}\n');
        at('packages/core/lib/b.dart').writeAsStringSync('class B {}\n');
        at('packages/core/test/a_test.dart').writeAsStringSync(
            "import 'package:core/a.dart';\nvoid main() {}\n");

        final json = jsonDecode(out(['--report', '--format=json'])) as Map;

        expect(json['untested'], ['packages/core/lib/b.dart']);
      });

      test('what flutter gen-l10n writes is generated, in a sub-package too',
          () {
        libFile('main.dart').writeAsStringSync('void main() {}\n');
        at('packages/core/pubspec.yaml').writeAsStringSync('name: core\n');
        for (final package in ['', 'packages/core/']) {
          at('${package}l10n.yaml').writeAsStringSync('');
          for (final name in [
            'app_localizations',
            'app_localizations_en',
            'helpers',
          ]) {
            at('${package}lib/l10n/$name.dart').writeAsStringSync('\n');
          }
        }

        final json = jsonDecode(out(['--report', '--format=json'])) as Map;

        expect(json['untested'], [
          'lib/l10n/helpers.dart',
          'lib/main.dart',
          'packages/core/lib/l10n/helpers.dart',
        ]);
        expect(out(['--map']), contains(' · 3 files no test reaches. Run'));
      });

      test('a plugin is reached through the tests of its example/ app', () {
        libFile('plugin.dart').writeAsStringSync('class P {}\n');
        libFile('other.dart').writeAsStringSync('class O {}\n');
        at('example/pubspec.yaml').writeAsStringSync('name: demo_example\n');
        at('example/lib/main.dart').writeAsStringSync(
            "import 'package:demo/plugin.dart';\nvoid main() {}\n");
        at('example/lib/unused.dart').writeAsStringSync('\n');
        at('example/integration_test/app_test.dart').writeAsStringSync(
            "import 'package:demo_example/main.dart';\nvoid main() {}\n");

        final json = jsonDecode(out(['--report', '--format=json'])) as Map;

        expect(json['untested'], ['lib/other.dart']);
      });

      test('past ten, the text says how many it left out, and where', () {
        for (var i = 10; i < 22; i++) {
          libFile('f$i.dart').writeAsStringSync('\n');
        }

        final text = out(['--report']);

        expect(text, contains('12 files no test reaches:'));
        expect(text, contains('┃     lib/f19.dart\n'));
        expect(text, isNot(contains('┃     lib/f20.dart\n')));
        expect(text, contains('(+2 more — --format=json lists them all)'));
      });
    });

    test('names the most imported files and the features', () {
      at('lib/core/theme.dart').writeAsStringSync('class Theme {}\n');
      at('lib/auth/login.dart')
          .writeAsStringSync("import '../core/theme.dart';\n");
      libFile('main.dart').writeAsStringSync(
        "import 'auth/login.dart';\nimport 'core/theme.dart';\n"
        'void main() {}\n',
      );

      final text = out(['--report']);

      expect(text, contains('Most imported:'));
      expect(text, contains('2  lib/core/theme.dart'));
      expect(text, contains('Strongest coupling:'));
      expect(text, contains('lib/auth → lib/core  (1 import)'));
    });

    test('the feature table keeps to the ten most coupled features', () {
      // Twelve features: f0..f9 each import `core`, and lonely has no edge.
      at('lib/core/c.dart').writeAsStringSync('class C {}\n');
      at('lib/lonely/l.dart').writeAsStringSync('class L {}\n');
      for (var i = 0; i < 10; i++) {
        at('lib/f$i/x.dart').writeAsStringSync("import '../core/c.dart';\n");
      }

      final text = out(['--report']);

      expect(text, contains('lib/core '));
      expect(text, isNot(contains('lib/lonely ')));
      expect(text, contains('(+2 less coupled — --format=json lists every'));
    });

    test('a cut coupling list says how many it left out, and where (#404)', () {
      at('lib/core/c.dart').writeAsStringSync('class C {}\n');
      String coupling(int features) {
        for (var i = 0; i < features; i++) {
          at('lib/f$i/x.dart').writeAsStringSync("import '../core/c.dart';\n");
        }
        return out(['--report']).split('Strongest coupling:\n').last;
      }

      expect(coupling(5), isNot(contains('more')));
      expect(
          coupling(6),
          contains('(1 import)\n'
              '┃     (+1 more — --format=json lists them all)\n'));
    });

    test('--format=mermaid prints only the diagram', () {
      writeProject();

      final result = run(['--report', '--format=mermaid']);

      expect(result.exitCode, 0);
      expect(result.stdout, startsWith('flowchart LR\n'));
      expect(result.stdout, isNot(contains('┏━━')));
      expect(result.stdout, contains('linkStyle'), reason: 'the a-b-c cycle');
      expect(result.stdout, contains('class '), reason: 'dead.dart is dashed');
    });

    test('--format=mermaid warns past 50,000 characters too (#348)', () {
      // Long paths pass Mermaid's maxTextSize well before its 500 edges.
      for (var i = 0; i < 300; i++) {
        libFile('${'long_name_' * 19}$i.dart')
            .writeAsStringSync('class A$i {}\n');
      }

      final result = run(['--report', '--format=mermaid']);

      expect(result.exitCode, 0);
      expect((result.stdout as String).length, greaterThan(50000));
      expect(result.stderr, contains('characters is past the 50000 Mermaid'));
    });

    test('--format=dot prints a digraph', () {
      writeProject();

      final dot = out(['--report', '--format=dot']);

      expect(dot, startsWith('digraph imports {'));
      expect(dot, contains('"lib/a.dart" -> "lib/c.dart"'));
    });

    test('--format=json is a document, and keeps the exit code', () {
      writeProject();

      final result = run(['--report', '--format=json', '--exit-if-changed']);

      expect(result.exitCode, 1, reason: 'the cycle and the dead file');
      final report = jsonDecode(result.stdout as String) as Map;
      expect(report['schemaVersion'], 1);
      expect(report['unreachable'], contains('lib/dead.dart'));
      expect(report['cycles'] as List, hasLength(1));
    });

    test('--format=sarif is a SARIF log, and keeps the exit code (#78)', () {
      writeProject();

      final result = run(['--report', '--format=sarif', '--exit-if-changed']);

      expect(result.exitCode, 1, reason: 'the cycle and the dead file');
      final log = jsonDecode(result.stdout as String) as Map;
      expect(log['version'], '2.1.0');
      final results = ((log['runs'] as List).single as Map)['results'] as List;
      expect(
        [for (final r in results.cast<Map>()) r['ruleId']],
        // dead.dart, and model.dart with the part it carries.
        ['import-cycle', ...List.filled(3, 'unreachable-file')],
      );
    });

    test('--format=sarif with nothing to scan is still a log (#78)', () {
      Directory('${temp.path}/lib').deleteSync(recursive: true);

      final result = run(['--report', '--format=sarif']);

      expect(result.exitCode, 0);
      final log = jsonDecode(result.stdout as String) as Map;
      expect(((log['runs'] as List).single as Map)['results'], isEmpty);
    });

    test('--feature-depth splits features one folder deeper', () {
      at('lib/features/auth/login.dart')
          .writeAsStringSync("import '../home/home.dart';\n");
      at('lib/features/home/home.dart').writeAsStringSync('class Home {}\n');

      final report = jsonDecode(
        out(['--report', '--format=json', '--feature-depth=2']),
      ) as Map;

      expect(
        (report['metrics'] as Map)['coupling'],
        [
          {
            'from': 'lib/features/auth',
            'to': 'lib/features/home',
            'edges': 1,
          },
        ],
      );
    });

    test('names a dependency nothing imports, and one shipped as dev-only', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  http: any
  intl: any
dev_dependencies:
  mocktail: any
''');
      libFile('main.dart').writeAsStringSync(
        "import 'package:http/http.dart';\n"
        "import 'package:mocktail/mocktail.dart';\n"
        'void main() {}\n',
      );

      final result = run(['--report', '--exit-if-changed']);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('1 dependency in pubspec.yaml nothing '));
      expect(result.stdout, contains('     intl'));
      expect(result.stdout, contains('mocktail — lib/main.dart'));
    });

    test('an unused dependency warns, but never fails --exit-if-changed', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  intl: any
''');
      libFile('demo.dart').writeAsStringSync('class Demo {}\n');

      final result = run(['--report', '--exit-if-changed']);

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('     intl'));
      expect(result.stdout, contains('0 findings, 1 warning'));
    });

    test('ignored_dependencies keeps a dependency out of the report', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  flutter_native_splash: any
tidy_imports:
  ignored_dependencies:
    - flutter_native_splash
''');
      libFile('main.dart').writeAsStringSync('void main() {}\n');

      final result = run(['--report', '--exit-if-changed']);

      expect(result.exitCode, 0, reason: '${result.stdout}');
      expect(result.stdout, contains('pubspec.yaml agrees with the imports'));
    });

    test('--format=json carries the dependency audit', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  intl: any
''');
      libFile('main.dart').writeAsStringSync('void main() {}\n');

      final report = jsonDecode(out(['--report', '--format=json']))
          as Map<String, Object?>;

      expect(report['dependencies'], {
        'unused': ['intl'],
        'devOnly': <Object?>[],
        'testOnly': <Object?>[],
      });
    });

    test('a dependency only tests import warns, but never fails', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  http: any
''');
      libFile('demo.dart').writeAsStringSync('class Demo {}\n');
      at('test/demo_test.dart').writeAsStringSync(
        "import 'package:http/http.dart';\nvoid main() {}\n",
      );

      final result = run(['--report', '--exit-if-changed']);

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('1 dependency only tests and tools '));
      expect(result.stdout, contains('http — test/demo_test.dart'));
      expect(result.stdout, contains('0 findings, 1 warning'));
    });

    test('a dependency used only by a build hook is not unused', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  hooks: any
''');
      at('hook/build.dart').writeAsStringSync(
        "import 'package:hooks/hooks.dart';\nvoid main() {}\n",
      );
      libFile('demo.dart').writeAsStringSync('class Demo {}\n');

      final result = run(['--report', '--exit-if-changed']);

      expect(result.exitCode, 0, reason: '${result.stdout}');
      expect(result.stdout, contains('pubspec.yaml agrees with the imports'));
    });

    test('--format=json with nothing to scan is still a document', () {
      Directory('${temp.path}/lib').deleteSync(recursive: true);

      final result = run(['--report', '--format=json']);

      expect(result.exitCode, 0);
      final report = jsonDecode(result.stdout as String) as Map;
      expect(report['schemaVersion'], 1);
      expect(report['files'], isEmpty);
      expect(report['summary'], {
        'files': 0,
        'cycles': 0,
        'unreachable': 0,
        'forbidden': 0,
        'devOnly': 0,
      });
      expect(
        report['dependencies'],
        {'unused': [], 'devOnly': [], 'testOnly': []},
      );
      expect(result.stderr, contains('nothing to report'));
    });

    test('--exit-if-changed with nothing in scope says why in errors (#340)',
        () {
      libFile('main.dart').writeAsStringSync('void main() {}\n');
      final typo =
          run(['--report', '--exit-if-changed', '--format=json', 'nomatch']);
      Directory('${temp.path}/lib').deleteSync(recursive: true);
      final empty = run(['--report', '--exit-if-changed', '--format=json']);

      for (final (result, says) in [
        (typo, 'no file in scope'),
        (empty, 'nothing to check'),
      ]) {
        expect(result.exitCode, 1, reason: says);
        final report = jsonDecode(result.stdout as String) as Map;
        expect(report['ok'], false, reason: says);
        expect((report['errors'] as List).single, contains(says));
      }
    });

    test('an unknown --format is an error line', () {
      final result = run(['--report', '--format=svg']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('svg'));
    });

    test('--format without --report is an error', () {
      final result = run(['--format=dot']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('--report'));
    });

    test('a --feature-depth below 1 is an error', () {
      final result = run(['--report', '--feature-depth=0']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('--feature-depth'));
    });
  });

  test('an unreadable file is one error line, not a stack trace', () {
    libFile('main.dart').writeAsStringSync(unsorted);
    libFile('latin.dart').writeAsBytesSync(
        [...utf8.encode('// caf'), 0xE9, ...utf8.encode('\nclass L {}\n')]);

    final result = run();

    expect(result.exitCode, 1);
    expect(result.stderr, contains('could not read'));
    expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
    expect(libFile('main.dart').readAsStringSync(), sorted,
        reason: 'the readable file is still sorted');
  });

  test('--help says where the docs and the issue tracker are (#30)', () {
    final result = run(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('tidy_imports/tree/main/docs'));
    expect(result.stdout, contains('tidy_imports/issues'));
  });

  test('an unknown flag is one error line, not a stack trace', () {
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    final result = run(['--sort-exprots']);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('Could not find an option named'));
    expect(result.stderr, contains('--help'));
    expect(
      result.stderr,
      isNot(contains('package:args')),
      reason: 'it used to reach the top of main() with eight frames under it',
    );
    expect(file.readAsStringSync(), unsorted);
  });

  test('a pubspec with no name: is an error, not a TypeError', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync('description: none\n');
    libFile('main.dart').writeAsStringSync(unsorted);

    final result = run();

    expect(result.exitCode, 1);
    expect(result.stderr, contains('declares no `name:`'));
    expect(
      result.stderr,
      isNot(contains('is not a subtype of')),
      reason: "the name is what tells the project's own imports apart, so "
          'there is no run without it — but the cast named only two types',
    );
  });

  test('a pubspec that does not parse is an error, not a YamlException', () {
    File('${temp.path}/pubspec.yaml')
        .writeAsStringSync('name: demo\n  bad_indent: nope\n');
    libFile('main.dart').writeAsStringSync(unsorted);

    final result = run();

    expect(result.exitCode, 1);
    expect(result.stderr, contains('pubspec.yaml could not be read'));
    expect(result.stderr, isNot(contains('package:yaml')));
  });

  test('reports an invalid file pattern instead of crashing', () {
    libFile('main.dart').writeAsStringSync(unsorted);

    final result = run(['lib/[a-z.dart']);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('invalid file pattern'));
    expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
  });

  test('a blank file pattern is an error, not every file (#338)', () {
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    for (final args in [
      [''],
      ['--report', ''],
    ]) {
      final result = run(args);

      expect(result.exitCode, 1, reason: '$args');
      expect(result.stderr,
          startsWith('Error: a blank file pattern matches every file.'),
          reason: '$args');
    }
    expect(file.readAsStringSync(), unsorted);
  });

  test('a pattern after -- that starts with a dash still filters', () {
    final file = libFile('main.dart')..writeAsStringSync(unsorted);

    final result = run(['--', '-matches-nothing']);

    expect(result.exitCode, 0);
    expect(
      file.readAsStringSync(),
      unsorted,
      reason: 'it was dropped, so the run sorted every file instead',
    );
  });

  test('--report with a bad pattern after -- is an error line', () {
    libFile('main.dart').writeAsStringSync(unsorted);

    final result = run(['--report', '--', '-[']);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('invalid file pattern'));
    expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
  });

  test('a directory that cannot be listed is one error line', () {
    libFile('main.dart').writeAsStringSync(unsorted);
    final locked = Directory('${temp.path}/test/locked')
      ..createSync(recursive: true);
    Process.runSync('chmod', ['000', locked.path]);
    addTearDown(() => Process.runSync('chmod', ['755', locked.path]));

    for (final args in [
      <String>[],
      ['--report']
    ]) {
      final result = run(args);

      expect(result.exitCode, 1, reason: '$args');
      expect(result.stderr, contains('could not list /test/locked'));
      expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
    }
  },
      // Windows has no chmod, and root lists a 000 directory anyway.
      skip: Platform.isWindows ||
          Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

  test('a sub-package under packages/ is sorted as its own package', () {
    File('${temp.path}/packages/core/pubspec.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync('name: core\n');
    final file = File('${temp.path}/packages/core/lib/a.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync("import 'package:core/b.dart';\n"
          "import 'package:http/http.dart';\n"
          "import 'dart:io';\n");
    const expected = '''
// Dart imports:
import 'dart:io';

// Package imports:
import 'package:http/http.dart';

// Project imports:
import 'package:core/b.dart';
''';

    expect(run().exitCode, 0);
    expect(file.readAsStringSync(), expected);

    // Run inside the sub-package, the way melos runs it: the same answer, so
    // the two runs never undo each other.
    final inside = Process.runSync(
      Platform.resolvedExecutable,
      [cli, '--exit-if-changed'],
      workingDirectory: '${temp.path}/packages/core',
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    expect(inside.exitCode, 0, reason: '${inside.stdout}${inside.stderr}');
  });

  test('--relative-imports rewrites inside a sub-package lib/', () {
    File('${temp.path}/packages/core/pubspec.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync('name: core\n');
    final file = File('${temp.path}/packages/core/lib/src/a.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync("import 'package:core/src/b.dart';\n");

    expect(run(['--relative-imports']).exitCode, 0);
    expect(file.readAsStringSync(), contains("import 'b.dart';"));
  });

  group('a sub-package with a config of its own (#63)', () {
    File at(String path, [String content = unsorted]) =>
        File('${temp.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(content);

    // `package:demo/` is a foreign package inside `core` and `util`.
    const grouped = '''
// Dart imports:
import 'dart:io';

// Package imports:
import 'package:demo/z.dart';

void main() {}
''';
    const flat = '''
import 'dart:io';

import 'package:demo/z.dart';

void main() {}
''';

    setUp(() {
      at('packages/core/pubspec.yaml', 'name: core\n');
      at('packages/core/tidy_imports.yaml', 'flat: true\n');
      at('packages/util/pubspec.yaml', 'name: util\n');
    });

    test('is sorted by it from the root, the others by the root config', () {
      final core = at('packages/core/lib/a.dart');
      final util = at('packages/util/lib/a.dart');

      final result = run();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(core.readAsStringSync(), flat);
      expect(util.readAsStringSync(), grouped);

      // Run inside the package, the way melos runs it: nothing to undo.
      final inside = Process.runSync(
        Platform.resolvedExecutable,
        [cli, '--exit-if-changed'],
        workingDirectory: '${temp.path}/packages/core',
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(inside.exitCode, 0, reason: '${inside.stdout}${inside.stderr}');
    });

    test('an empty tidy_imports: key is no config of its own (#154)', () {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\ntidy_imports:\n  flat: true\n');
      at('packages/util/pubspec.yaml',
          'name: util\ntidy_imports:\n  # flat: false\n');
      final util = at('packages/util/lib/a.dart');

      final result = run(['--strict-config']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(util.readAsStringSync(), flat, reason: "the root's config");
    });

    test('a flag typed at the root still wins over it', () {
      final core = at('packages/core/lib/a.dart');

      expect(run(['--no-flat']).exitCode, 0);
      expect(core.readAsStringSync(), grouped);
    });

    test('--strict-config refuses on its problems and writes nothing', () {
      at('packages/core/tidy_imports.yaml', 'sort_export: true\n');
      final core = at('packages/core/lib/a.dart');
      final main = libFile('main.dart')..writeAsStringSync(unsorted);

      final result = run(['--strict-config']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('Error: packages/core: unknown option'));
      expect(core.readAsStringSync(), unsorted);
      expect(main.readAsStringSync(), unsorted);
    });

    test('its ignored_files match the path from the sub-package root', () {
      at('packages/core/tidy_imports.yaml', r'''
ignored_files:
  - ^/lib/skip\.dart$
''');
      final skipped = at('packages/core/lib/skip.dart');
      final core = at('packages/core/lib/a.dart');
      final rootSkip = libFile('skip.dart')..writeAsStringSync(unsorted);

      expect(run().exitCode, 0);
      expect(skipped.readAsStringSync(), unsorted);
      expect(core.readAsStringSync(), grouped);
      expect(rootSkip.readAsStringSync(), sorted,
          reason: 'a sub-package pattern says nothing about the root');
    });

    test('its include_files match the path from the sub-package root (#324)',
        () {
      at('packages/core/tidy_imports.yaml', 'include_files:\n  - ^/tool/\n');
      at('packages/core/lib/a.dart', grouped);
      final tool = at('packages/core/tool/x.dart');
      final rootTool = at('tool/x.dart');

      final check = run(['--exit-if-changed']);
      expect(check.exitCode, 1);
      expect(
          check.stdout, contains('Needs sorting: /packages/core/tool/x.dart'));
      // A run narrowed to another file leaves it alone.
      expect(run(['packages/core/lib/a.dart']).exitCode, 0);
      expect(tool.readAsStringSync(), unsorted);

      expect(run().exitCode, 0);
      expect(tool.readAsStringSync(), grouped);
      expect(rootTool.readAsStringSync(), unsorted,
          reason: 'a sub-package pattern says nothing about the root');
    });

    test('a package its include_files reach keeps its own config (#324)', () {
      at('packages/core/tidy_imports.yaml', 'include_files:\n  - ^/example/\n');
      at('packages/core/lib/a.dart', grouped);
      at('packages/core/example/pubspec.yaml', 'name: ex\n');
      at('packages/core/example/tidy_imports.yaml',
          'flat: true\nignored_files:\n  - ^/lib/gen\\.dart\$\n');
      final example = at('packages/core/example/lib/main.dart');
      final skipped = at('packages/core/example/lib/gen.dart');

      expect(run().exitCode, 0);
      expect(example.readAsStringSync(), flat);
      expect(skipped.readAsStringSync(), unsorted);
    });

    test('a file named alone gets its include_files as a root run does (#326)',
        () {
      at('packages/core/tidy_imports.yaml', 'include_files:\n  - ^/tool/\n');
      at('packages/core/lib/a.dart', grouped);
      at('packages/core/tool/x.dart');
      at('packages/core/web/y.dart');
      const pubspec = 'name: core\ndependencies:\n  b: any\n  a: any\n';
      final corePubspec = at('packages/core/pubspec.yaml', pubspec);

      // The staged file, as a pre-commit hook hands it over: it fails as root
      // CI fails on it.
      final check = run(['--exit-if-changed', 'packages/core/tool/x.dart']);
      expect(check.exitCode, 1, reason: '${check.stdout}${check.stderr}');
      expect(
          check.stdout, contains('Needs sorting: /packages/core/tool/x.dart'));

      // A named file the run still leaves out sorts no pubspec.
      expect(run(['--sort-pubspec', 'packages/core/web/y.dart']).exitCode, 0);
      expect(corePubspec.readAsStringSync(), pubspec);
    });

    test('so does one in a package only a parent include_files reach (#326)',
        () {
      at('packages/core/tidy_imports.yaml',
          'include_files:\n  - ^/example/lib/\n');
      at('packages/core/lib/a.dart', grouped);
      at('packages/core/example/pubspec.yaml', 'name: core_example\n');
      at('packages/core/example/tidy_imports.yaml',
          'include_files:\n  - ^/tool/\n');
      at('packages/core/example/lib/b.dart', grouped);
      at('packages/core/example/tool/y.dart');

      final check =
          run(['--exit-if-changed', 'packages/core/example/tool/y.dart']);
      expect(check.exitCode, 1, reason: '${check.stdout}${check.stderr}');
      expect(check.stdout,
          contains('Needs sorting: /packages/core/example/tool/y.dart'));
    });
  });

  test('a file that cannot be written is one error line, and the run goes on',
      () {
    final locked = libFile('a.dart')..writeAsStringSync(unsorted);
    final open = libFile('b.dart')..writeAsStringSync(unsorted);
    setReadOnly(locked, true);
    addTearDown(() => setReadOnly(locked, false));

    final result = run();

    expect(result.exitCode, 1);
    expect(result.stderr, contains('could not write /lib/a.dart'));
    expect(result.stderr, isNot(contains('#0 ')), reason: 'no stack trace');
    expect(open.readAsStringSync(), sorted,
        reason: 'the file after it is still sorted');
  });

  test('a byte order mark survives the rewrite', () {
    const bom = [0xEF, 0xBB, 0xBF];
    final file = libFile('main.dart')
      ..writeAsBytesSync([...bom, ...utf8.encode(unsorted)]);

    expect(run().exitCode, 0);
    expect(file.readAsBytesSync(), [...bom, ...utf8.encode(sorted)]);
  });

  test('the first line break decides the line ending (#52)', () {
    final file = libFile('main.dart')
      ..writeAsStringSync(
          unsorted.replaceFirst('void', "const s = 'a';\r\nvoid"));

    expect(run().exitCode, 0);
    expect(
      file.readAsStringSync(),
      sorted.replaceFirst('void', "const s = 'a';\nvoid"),
      reason: 'one CRLF line turned the whole LF file into CRLF, and '
          'dart format, which reads the first line break, turned it back',
    );
  });

  test('a lone \\r inside a string survives the sort (#149)', () {
    final file = libFile('main.dart')
      ..writeAsStringSync(
          unsorted.replaceFirst('void', "const s = '''a\rb''';\nvoid"));

    expect(run().exitCode, 0);
    expect(file.readAsStringSync(),
        sorted.replaceFirst('void', "const s = '''a\rb''';\nvoid"));
  });

  test('a write that fails partway puts the old bytes back (#62)', () {
    final disk = _FullDisk(utf8.encode('original'));

    expect(() => files.rewrite(disk, 'sorted'),
        throwsA(isA<FileSystemException>()));
    expect(utf8.decode(disk.bytes), 'original');
  });

  // The barrel is the public API, and docs/library-api.md says what is in it:
  // a name in one and not the other fails (#95, #328). Everything else lives
  // in lib/src/, which bin/ imports directly.
  test('the barrel exports what docs/library-api.md documents, no more', () {
    final barrel = File('lib/tidy_imports.dart').readAsStringSync();
    final exports =
        RegExp(r"^export '[^']+'(\s+show\s+([^;]+))?;", multiLine: true)
            .allMatches(barrel)
            .toList();
    expect(exports, isNotEmpty);
    expect([
      for (final e in exports)
        if (e[1] == null) e[0]
    ], isEmpty, reason: 'an export without show makes every name in it public');
    final shown = {
      for (final e in exports)
        for (final name in e[2]!.split(',')) name.trim(),
    };
    // The first cell of each table row: `name(…)`, `Type.member(…)`.
    final page = File('docs/library-api.md').readAsStringSync();
    final documented = {
      for (final row
          in RegExp(r'^\| (.+?) \|', multiLine: true).allMatches(page))
        for (final name in RegExp(r'`([A-Za-z_]\w*)').allMatches(row[1]!))
          name[1]!,
    };

    expect(shown, documented);
    expect(
      [
        for (final entry in Directory('lib').listSync())
          entry.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty)
      ]..sort(),
      ['src', 'tidy_imports.dart'],
      reason: 'a library beside the barrel is public too',
    );
  });

  test('--sort-pubspec and --doctor --apply keep a byte order mark (#54)', () {
    const bom = [0xEF, 0xBB, 0xBF];
    final pubspec = File('${temp.path}/pubspec.yaml')
      ..writeAsBytesSync([
        ...bom,
        ...utf8.encode('name: demo\ndependencies:\n  b: any\n  a: any\n'),
      ]);

    expect(run(['--sort-pubspec']).exitCode, 0);
    expect(pubspec.readAsBytesSync().take(3), bom);

    File('${temp.path}/analysis_options.yaml')
        .writeAsStringSync('linter:\n  rules:\n    - directives_ordering\n');
    expect(run(['--doctor', '--apply']).exitCode, 0);
    expect(utf8.decode(pubspec.readAsBytesSync()), contains('flat: true'));
    expect(pubspec.readAsBytesSync().take(3), bom);
  });

  test('--exit-if-changed fails when no file matches (#64)', () {
    libFile('main.dart').writeAsStringSync(sorted);

    final result = run(['--exit-if-changed', 'lib/fetaures/']);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('no Dart file to check'));
  });

  test('--exit-if-changed passes when every file named is left out (#91)', () {
    libFile('main.dart').writeAsStringSync(sorted);
    File('${temp.path}/example/main.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(unsorted);

    final staged = run(['--exit-if-changed', 'example/main.dart']);
    final typo = run(['--exit-if-changed', 'lib/typo.dart']);

    expect(staged.exitCode, 0, reason: '${staged.stderr}');
    expect(typo.exitCode, 1);
    expect(typo.stderr, contains('no Dart file to check'));
  });

  test('leaves a generated file to its generator (#71)', () {
    const headers = [
      '// GENERATED CODE - DO NOT MODIFY BY HAND\n\n',
      '// Mocks generated by Mockito 5.4.4 from annotations\n'
          '// in demo/test/a_test.dart.\n'
          '// Do not manually edit this file.\n\n',
      '// This file is automatically generated, so please do not edit it.\n'
          '// @generated by `flutter_rust_bridge`@ 2.14.0-beta.2.\n\n',
      '// This file is automatically generated, so please do not edit it.\n'
          '// Generated by `flutter_rust_bridge`@ 2.0.0.\n\n',
      '// Copyright 2013 The Flutter Authors\n'
          '// Use of this source code is governed by a BSD-style license.\n'
          '// found in the LICENSE file.\n'
          '// Autogenerated from Pigeon, do not edit directly.\n\n',
      '// Autogenerated from Pigeon (v22.0.0), do not edit directly.\n\n',
    ];
    final generated = {
      for (final (i, header) in headers.indexed)
        libFile('g$i.dart')..writeAsStringSync('$header$unsorted'):
            '$header$unsorted',
    };
    final own = libFile('main.dart')..writeAsStringSync(unsorted);
    const mention = '// Uses the API that flutter_rust_bridge generates.\n\n';
    final mentions = libFile('api.dart')
      ..writeAsStringSync('$mention$unsorted');

    expect(run().exitCode, 0);

    expect(own.readAsStringSync(), sorted);
    expect(mentions.readAsStringSync(), '$mention$sorted');
    generated.forEach((file, text) => expect(file.readAsStringSync(), text));
    expect(run(['--exit-if-changed']).exitCode, 0);
  });

  test('the summary leaves a generated file out of its count (#82)', () {
    libFile('main.dart').writeAsStringSync(sorted);
    libFile('model.g.dart').writeAsStringSync(
      '// GENERATED CODE - DO NOT MODIFY BY HAND\n\n$unsorted',
    );

    final result = run(['--exit-if-changed']);

    expect(result.exitCode, 0);
    expect(
      result.stdout,
      contains('Checked 1 file, 0 need sorting, 1 generated left alone'),
    );
  });

  test('leaves the files flutter gen-l10n writes to it (#323)', () {
    File write(String path) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(unsorted);
    List<Object?> check(String key) => (jsonDecode(
            run(['--exit-if-changed', '--format=json']).stdout as String)
        as Map<String, Object?>)[key] as List<Object?>;

    // An empty l10n.yaml: arb-dir lib/l10n, the output beside it.
    File('${temp.path}/l10n.yaml').writeAsStringSync('');
    write('lib/l10n/app_localizations.dart');
    expect(check('skipped'), [
      {'path': 'lib/l10n/app_localizations.dart', 'reason': 'generated'},
    ]);

    File('${temp.path}/l10n.yaml').writeAsStringSync('arb-dir: lib/i18n\n'
        'output-dir: ./lib/l10n/gen/\n'
        'output-localization-file: strings.dart\n');
    write('lib/l10n/gen/strings.dart');
    write('lib/l10n/gen/strings_pt_BR.dart');
    // Not a file gen-l10n writes.
    write('lib/l10n/gen/helpers.dart');
    write('lib/l10n/gen/strings_x/a.dart');
    write('lib/l10n/gen/strings_extensions.dart');

    expect(
        check('skipped'),
        unorderedEquals([
          {'path': 'lib/l10n/gen/strings.dart', 'reason': 'generated'},
          {'path': 'lib/l10n/gen/strings_pt_BR.dart', 'reason': 'generated'},
        ]));
    expect(
        [for (final file in check('changed')) (file as Map)['path']],
        unorderedEquals([
          'lib/l10n/app_localizations.dart',
          'lib/l10n/gen/helpers.dart',
          'lib/l10n/gen/strings_x/a.dart',
          'lib/l10n/gen/strings_extensions.dart',
        ]));
  });

  test('--exit-if-changed counts the files it checked', () {
    libFile('main.dart').writeAsStringSync(sorted);

    final result = run(['--exit-if-changed']);

    expect(result.exitCode, 0);
    expect(
      result.stdout,
      contains('Checked 1 file, 0 need sorting'),
      reason: 'a clean run used to say "Checked 0 files"',
    );
  });

  group('--mcp (#142)', () {
    /// One session as an MCP client runs it: each of [requests] a line on
    /// stdin, then stdin closed. The answers, one per line of stdout.
    Future<List<Map<String, Object?>>> session(List<Object> requests,
        {Map<String, String>? environment, String? at}) async {
      final process = await Process.start(
        Platform.resolvedExecutable,
        [cli, '--mcp'],
        workingDirectory: at ?? temp.path,
        environment: environment,
      );
      final lines = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .toList();
      final stderr = process.stderr.drain<void>();
      for (final request in requests) {
        request is List<int>
            ? process.stdin.add(request)
            : process.stdin
                .writeln(request is String ? request : jsonEncode(request));
      }
      await process.stdin.close();
      expect(await process.exitCode, 0);
      await stderr;
      return [
        for (final line in await lines) jsonDecode(line) as Map<String, Object?>
      ];
    }

    Map<String, Object?> call(int id, String tool, Object arguments) => {
          'jsonrpc': '2.0',
          'id': id,
          'method': 'tools/call',
          'params': {'name': tool, 'arguments': arguments},
        };

    /// The JSON document a tool call answered with.
    Map<String, Object?> document(Map<String, Object?> answer) =>
        jsonDecode((answer['result'] as Map)['content'][0]['text'] as String)
            as Map<String, Object?>;

    /// The folder a tool call says it is about (#434).
    String folder(Map<String, Object?> answer) =>
        ((answer['result'] as Map)['content'][1]['text'] as String)
            .split('\n')
            .first
            .replaceFirst('Folder: ', '');

    /// The result of a call with a bad argument: [text], then the folder.
    Map<String, Object> refused(String text) => {
          'content': [
            {'type': 'text', 'text': text},
            {'type': 'text', 'text': startsWith('Folder: ')},
          ],
          'isError': true,
        };

    setUp(() {
      libFile('main.dart').writeAsStringSync(unsorted);
      libFile('z.dart').writeAsStringSync('\n');
      File('${temp.path}/test/z_test.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync("import 'package:demo/z.dart';\n");
    });

    test('lists the tools and answers each with its mode\'s document',
        () async {
      Set<String> scratch() => {
            for (final entry in Directory.systemTemp.listSync())
              if (entry.path.contains('tidy_imports_mcp')) entry.path,
          };
      final scratchBefore = scratch();
      final [
        init,
        list,
        check,
        report,
        deps,
        context,
        badBudget,
        where,
        map,
        affected,
        sneaky,
        sneakyReport,
        typo,
        move,
        batch,
        both,
        stringly,
        sort
      ] = await session([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {
            'protocolVersion': '2025-06-18',
            'capabilities': {},
            'clientInfo': {'name': 'test', 'version': '0'},
          },
        },
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
        {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
        call(3, 'check_imports', {}),
        call(4, 'import_report', {}),
        // A whole number, as the description says, not only a string.
        call(5, 'file_deps', {
          'paths': ['lib/z.dart'],
          'depth': 2,
        }),
        call(18, 'context', {'path': 'lib/z.dart', 'budget': 1}),
        call(19, 'context', {'path': 'lib/z.dart', 'budget': '1'}),
        call(6, 'where', {'query': 'package:demo/z.dart'}),
        call(11, 'project_map', {}),
        // Plain paths are "paths", as in file_deps; "files" are patterns.
        call(9, 'affected_tests', {
          'paths': ['lib/z.dart']
        }),
        call(12, 'affected_tests', {'since': '--output=out.txt'}),
        call(17, 'import_report', {'since': '--output=out.txt'}),
        call(13, 'file_deps', {
          'paths': ['lib/z.dart'],
          'dpeth': 'all',
        }),
        call(7, 'move_files', {'from': 'lib/z.dart', 'to': 'lib/core/z.dart'}),
        // Several moves are one --moves run, through a temporary file (#142).
        call(14, 'move_files', {
          'moves': [
            ['lib/z.dart', 'lib/core/z.dart'],
          ],
        }),
        call(15, 'move_files', {
          'moves': [
            ['lib/z.dart', 'lib/core/z.dart'],
          ],
          'from': 'lib/z.dart',
        }),
        call(16, 'move_files', {
          'from': 'lib/z.dart',
          'to': 'lib/core/z.dart',
          'dry_run': 'false',
        }),
        call(8, 'sort_imports', {}),
      ]);

      final info = init['result'] as Map;
      expect(info['protocolVersion'], '2025-06-18');
      expect(info['capabilities'], {'tools': {}, 'resources': {}});
      expect((info['serverInfo'] as Map)['name'], 'tidy_imports');

      final tools = {
        for (final tool in (list['result'] as Map)['tools'] as List)
          tool['name']: tool,
      };
      expect(tools.keys, [
        'sort_imports',
        'check_imports',
        'import_report',
        'file_deps',
        'why',
        'context',
        'where',
        'find_name',
        'uses',
        'add_missing_imports',
        'place_file',
        'project_map',
        'affected_tests',
        'extract_declaration',
        'move_files',
      ]);
      expect(tools['move_files']['annotations'],
          {'readOnlyHint': false, 'destructiveHint': true});
      expect(tools['file_deps']['annotations'], {'readOnlyHint': true});
      expect(tools['place_file']['annotations'], {'readOnlyHint': true});
      expect(tools['file_deps']['inputSchema']['required'], ['paths']);
      expect(tools.values.map((t) => t['inputSchema']['additionalProperties']),
          everyElement(false));
      expect(tools.values.map((t) => t['inputSchema']['properties'].keys),
          everyElement(contains('root')));

      // The instructions name every tool in backticks, and nothing in
      // backticks that is neither a tool nor an argument: a tool added,
      // renamed or removed cannot leave them behind (#399). Short: a client
      // may load them into every session.
      expect(info['instructions'], mcpInstructions);
      expect(mcpInstructions.length, lessThan(1700));
      final quoted = RegExp('`([^`]+)`')
          .allMatches(mcpInstructions)
          .map((m) => m[1])
          .toSet();
      expect(quoted, containsAll(tools.keys));
      expect(
          quoted.difference({
            ...tools.keys,
            for (final tool in tools.values)
              ...(tool['inputSchema']['properties'] as Map).keys,
          }),
          isEmpty);

      // Unsorted: the check fails, with the file and its diff. The tool did
      // not: isError is for a tool that failed.
      expect((check['result'] as Map)['isError'], false);
      expect(document(check)['ok'], false);
      final changed = document(check)['changed'] as List;
      final main = changed.firstWhere((c) => c['path'] == 'lib/main.dart');
      expect(main['diff'], contains('+// Dart imports:'));

      expect(document(report)['package'], 'demo');
      expect((deps['result'] as Map)['isError'], false);
      expect((document(deps)['deps'] as List).single['tests'],
          ['test/z_test.dart']);
      expect(
          ((document(context)['context'] as Map)['files'] as List)
              .map((file) => (file['path'], file['cut'])),
          [('lib/main.dart', true), ('test/z_test.dart', true)]);
      expect((badBudget['result'] as Map)['isError'], true);
      expect((document(where)['where'] as Map)['path'], 'lib/z.dart');
      expect(document(map)['map'], startsWith('<!-- tidy_imports:map -->'));
      expect(document(map)['map'], contains('Packages: `demo` at `.`'));
      expect((document(affected)['affected'] as List).single['path'],
          'test/z_test.dart');
      // A ref that git would read as an option never reaches git.
      expect((sneaky['result'] as Map)['isError'], true);
      expect((document(sneaky)['errors'] as List).single,
          contains('starts with "-"'));
      expect(tools['import_report']['inputSchema']['properties'].keys,
          ['patterns', 'since', 'full', 'feature_depth', 'root']);
      expect((sneakyReport['result'] as Map)['isError'], true);
      expect((document(sneakyReport)['errors'] as List).single,
          contains('starts with "-"'));
      expect(File('${temp.path}/out.txt').existsSync(), isFalse);
      // A misspelled argument is named, never dropped in silence.
      expect(
          typo['result'],
          refused('file_deps takes no argument "dpeth"; it takes "paths", '
              '"depth", "root".'));

      // A dry run unless told otherwise: the diff, and nothing moved.
      expect((move['result'] as Map)['isError'], false);
      expect(document(move)['changed'], isNotEmpty);
      expect(libFile('z.dart').existsSync(), isTrue);
      expect((batch['result'] as Map)['isError'], false);
      expect((document(batch)['moved'] as List).single,
          containsPair('to', 'lib/core/z.dart'));
      expect(libFile('z.dart').existsSync(), isTrue);
      expect(both['result'],
          refused('Give "moves", or "from" and "to", not both.'));
      expect(scratch(), scratchBefore, reason: 'the --moves file is deleted');
      // A string ran a dry run, never the move asked for.
      expect(stringly['result'], refused('"dry_run" must be true or false.'));

      expect((sort['result'] as Map)['isError'], false);
      expect(libFile('main.dart').readAsStringSync(), sorted);
    });

    test('a bad request gets an error, and the server goes on', () async {
      final deep = '${'[' * 200000}${']' * 200000}';
      final answers = await session([
        'not json',
        {'jsonrpc': '2.0', 'id': 1, 'method': 'prompts/list'},
        call(2, 'no_such_tool', {}),
        call(3, 'file_deps', {'paths': 'lib/z.dart'}),
        // After `--`: a pattern that matches nothing, never the flag.
        call(4, 'sort_imports', {
          'files': ['--remove-unused']
        }),
        // The system cuts an argument at a NUL: this one ran as "a", and
        // sorted every file.
        call(14, 'sort_imports', {
          'files': ['a\u0000b']
        }),
        // Each of these three stopped the server.
        [0xff, 0x0a],
        '{"jsonrpc":"2.0","id":$deep,"method":"ping"}',
        '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":$deep}}',
        // JSON-RPC 2.0 alone, and MCP forbids a null id.
        {'jsonrpc': '1.0', 'id': 7, 'method': 'ping'},
        {'id': 8, 'method': 'ping'},
        {'jsonrpc': '2.0', 'id': null, 'method': 'ping'},
        // A batch, which only 2025-03-26 requires, and that version is
        // answered with one that has none.
        [
          {'jsonrpc': '2.0', 'id': 11, 'method': 'ping'},
          {'jsonrpc': '2.0', 'id': 12, 'method': 'ping'},
        ],
        {
          'jsonrpc': '2.0',
          'id': 9,
          'method': 'initialize',
          'params': {'protocolVersion': '2025-03-26'},
        },
        // A client's error response gets no answer.
        {
          'jsonrpc': '2.0',
          'id': 13,
          'error': {'code': 1, 'message': 'x'},
        },
        // Past what the system passes to a process: it cannot start.
        call(10, 'sort_imports', {
          'files': ['x' * 2500000]
        }),
        // The oldest version it accepts gets the same instructions (#399).
        {
          'jsonrpc': '2.0',
          'id': 15,
          'method': 'initialize',
          'params': {'protocolVersion': '2024-11-05'},
        },
        {'jsonrpc': '2.0', 'id': 5, 'method': 'ping'},
      ]);

      expect([
        for (final a in answers) (a['error'] as Map?)?['code']
      ], [
        -32700, -32601, -32602, null, null, null, -32700, -32600, -32602, //
        -32600, -32600, -32600, -32600, null, null, null, null,
      ]);
      expect([
        for (final a in answers) a['id']
      ], [
        null, 1, 2, 3, 4, 14, null, null, 6, //
        7, 8, null, null, 9, 10, 15, 5,
      ]);
      // A bad argument is the model's to fix: a result it reads.
      expect(
          answers[3]['result'], refused('"paths" must be a list of strings.'));
      expect(document(answers[4])['changed'], isEmpty);
      expect(
          answers[5]['result'],
          refused('"files" holds a NUL character, which no program argument '
              'can hold.'));
      expect(libFile('main.dart').readAsStringSync(), unsorted);
      expect((answers[13]['result'] as Map)['protocolVersion'], '2025-11-25');
      expect((answers[13]['result'] as Map)['instructions'], mcpInstructions);
      final failed = answers[14]['result'] as Map;
      expect(failed['isError'], true);
      expect(failed['content'][0]['text'], startsWith('could not run'));
      expect((answers[15]['result'] as Map)['protocolVersion'], '2024-11-05');
      expect((answers[15]['result'] as Map)['instructions'], mcpInstructions);
      expect(answers.last['result'], isEmpty);
    });

    test('an id that is not a string or an integer is refused (#332)',
        () async {
      final answers = await session([
        // Infinity, which cannot be written back: it stopped the server.
        '{"jsonrpc":"2.0","id":1e400,"method":"ping"}',
        // Past 64 bits: it came back as 12345678901234567000.0.
        '{"jsonrpc":"2.0","id":12345678901234567890,"method":"ping"}',
        '{"jsonrpc":"2.0","id":1.5,"method":"ping"}',
        {'jsonrpc': '2.0', 'id': 2, 'method': 'ping'},
      ]);

      expect([
        for (final a in answers) (a['error'] as Map?)?['code']
      ], [
        -32600, -32600, -32600, null, //
      ]);
      expect([for (final a in answers) a['id']], [null, null, null, 2]);
    });

    test('find_name answers with --find\'s document (#296)', () async {
      final [found, nowhere] = await session([
        call(1, 'find_name', {
          'names': ['main'],
          'from': 'test/z_test.dart',
        }),
        call(2, 'find_name', {
          'names': ['Nowhere']
        }),
      ]);

      expect((found['result'] as Map)['isError'], false);
      expect((document(found)['find'] as List).single, {
        'name': 'main',
        'kind': 'function',
        'path': 'lib/main.dart',
        'declaredIn': 'lib/main.dart',
        'line': 4,
        'uri': 'package:demo/main.dart',
        'package': 'demo',
        'member': null,
        'exportedBy': [],
        'directive': "import 'package:demo/main.dart';",
        'source': 'project',
      });
      expect((nowhere['result'] as Map)['isError'], true);
      expect(document(nowhere)['errors'], [
        'no project file, dart: library or dependency declares Nowhere at '
            'its top level.'
      ]);
    });

    group('find_name in process (#313)', () {
      setUp(fakeDependencies);

      /// The document `--format=json --find` prints for [args].
      Map<String, Object?> printed(List<String> args) {
        final result = run(['--find', ...args, '--format=json']);
        return jsonDecode(result.stdout as String) as Map<String, Object?>;
      }

      test('answers with the document --find --format=json prints', () async {
        final [named, nowhere] = await session([
          call(1, 'find_name', {
            'names': ['Client', 'Completer'],
            'from': 'lib/a.dart',
          }),
          call(2, 'find_name', {
            'names': ['Client', 'Nowhere'],
          }),
        ]);

        expect((named['result'] as Map)['isError'], false);
        expect(document(named),
            printed(['Client', 'Completer', '--from', 'lib/a.dart']));
        expect((document(named)['find'] as List).map((e) => e['source']),
            ['project', 'dependency', 'transitive', 'sdk']);
        // An error is the tool's, as before: isError follows `errors`.
        expect((nowhere['result'] as Map)['isError'], true);
        expect(document(nowhere), printed(['Client', 'Nowhere']));
      });

      test('each call has a document of its own', () async {
        File('${temp.path}/.dart_tool/package_config.json').deleteSync();

        final [first, second] = await session([
          call(1, 'find_name', {
            'names': ['Client'],
          }),
          call(2, 'find_name', {
            'names': ['Client'],
          }),
        ]);

        // The same one warning, not two in the second, and no leftover.
        expect(document(first)['warnings'], hasLength(1));
        expect(document(second), document(first));
      });

      test(
          'what ends a run is an error in the document, and the server goes '
          'on', () async {
        File('${temp.path}/pubspec.yaml').deleteSync();

        final [first, second] = await session([
          call(1, 'find_name', {
            'names': ['Client'],
          }),
          call(2, 'find_name', {
            'names': ['Client'],
          }),
        ]);

        expect((first['result'] as Map)['isError'], true);
        expect(document(first)['ok'], false);
        expect((document(first)['errors'] as List).single,
            startsWith('pubspec.yaml not found in'));
        expect(document(second), document(first));
      });

      test('a change in a package is seen by the next call', () async {
        final process = await Process.start(
          Platform.resolvedExecutable,
          [cli, '--mcp'],
          workingDirectory: temp.path,
        );
        final answers = StreamIterator(process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter()));
        final stderr = process.stderr.drain<void>();
        Future<Map<String, Object?>> ask(int id, String name) async {
          process.stdin.writeln(jsonEncode(call(id, 'find_name', {
            'names': [name],
          })));
          expect(await answers.moveNext(), isTrue);
          return document(jsonDecode(answers.current) as Map<String, Object?>);
        }

        final before = await ask(1, 'Lazy');
        File('${temp.path}/.deps/collection_x/lib/collection_x.dart')
            .writeAsStringSync('class Client {}\nclass Renamed {}\n');
        final lazy = await ask(2, 'Lazy');
        final renamed = await ask(3, 'Renamed');
        await process.stdin.close();
        await answers.cancel();
        expect(await process.exitCode, 0);
        await stderr;

        expect(before['find'], hasLength(1));
        expect(lazy['find'], isEmpty);
        expect(renamed['find'], hasLength(1));
      });

      test('tools/list says it looks in dart: and the dependencies', () async {
        final [list] = await session([
          {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'},
        ]);

        final tool = ((list['result'] as Map)['tools'] as List)
            .firstWhere((tool) => tool['name'] == 'find_name');
        expect(tool['description'],
            allOf(contains('dart:'), contains('dependency'), contains('src/')));
      });
    });

    test('add_missing_imports answers with --add-missing\'s document (#297)',
        () async {
      libFile('a.dart').writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')..writeAsStringSync('var foo = Foo();\n');
      // The analyzer's report, recorded: no tool call runs it here.
      final analyzed = File('${temp.path}/analyze.json')
        ..writeAsStringSync(jsonEncode({
          'version': 1,
          'diagnostics': [
            {
              'code': 'undefined_function',
              'location': {
                'file': 'lib/b.dart',
                'range': {
                  'start': {'offset': 10, 'line': 1, 'column': 11},
                  'end': {'offset': 13},
                },
              },
            },
          ],
        }));

      final [added] = await session([
        call(1, 'add_missing_imports', {
          'files': ['lib/b.dart'],
        }),
      ], environment: {
        'TIDY_IMPORTS_ANALYZE_REPORT': analyzed.path
      });

      expect((added['result'] as Map)['isError'], false);
      // lib/main.dart writes package: imports, so this one is too.
      expect((document(added)['added'] as List).single['directive'],
          "import 'package:demo/a.dart';");
      expect(
          file.readAsStringSync(),
          "// Project imports:\nimport 'package:demo/a.dart';\n\n"
          'var foo = Foo();\n');
    });

    test('why answers with --why\'s document (#305)', () async {
      final [chain, none, typo] = await session([
        call(1, 'why', {'from': 'test/z_test.dart', 'to': 'lib/'}),
        call(2, 'why', {'from': 'lib/z.dart', 'to': 'test/'}),
        call(3, 'why', {'from': 'lib/z.dart', 'to': 'lib/nope.dart'}),
      ]);

      expect((chain['result'] as Map)['isError'], false);
      expect((document(chain)['why'] as Map)['chain'], hasLength(1));
      expect((none['result'] as Map)['isError'], false);
      expect((document(none)['why'] as Map)['chain'], isEmpty);
      expect((typo['result'] as Map)['isError'], true);
    });

    test('uses answers with --uses\'s document (#309)', () async {
      File('${temp.path}/lib/one.dart').writeAsStringSync('class Twin {}\n');
      File('${temp.path}/lib/two.dart').writeAsStringSync('class Twin {}\n');
      final [several, one] = await session([
        call(1, 'uses', {'name': 'Twin'}),
        call(2, 'uses', {'name': 'lib/two.dart:Twin'}),
      ]);

      expect((several['result'] as Map)['isError'], true);
      expect(document(several)['ambiguous'], true);
      expect(document(several)['candidates'], hasLength(2));
      expect((one['result'] as Map)['isError'], false);
      expect((document(one)['uses'] as Map)['files'], isEmpty);
    });

    test('extract_declaration is a dry run, and refuses with the candidates',
        () async {
      File('${temp.path}/lib/one.dart')
          .writeAsStringSync('class Twin {}\n\nclass One {}\n');
      File('${temp.path}/lib/two.dart').writeAsStringSync('class Twin {}\n');
      final to = File('${temp.path}/lib/new.dart');
      final [several, dry] = await session([
        call(1, 'extract_declaration', {'name': 'Twin', 'to': 'lib/new.dart'}),
        call(2, 'extract_declaration', {'name': 'One', 'to': 'lib/new.dart'}),
      ]);

      expect((several['result'] as Map)['isError'], true);
      expect(document(several)['ambiguous'], true);
      expect(document(several)['candidates'], hasLength(2));
      expect((dry['result'] as Map)['isError'], false);
      expect((document(dry)['changed'] as List).first['diff'],
          contains('+class One {}'));
      expect(to.existsSync(), isFalse);

      final [real] = await session([
        call(3, 'extract_declaration',
            {'name': 'One', 'to': 'lib/new.dart', 'dry_run': false}),
      ]);
      expect((real['result'] as Map)['isError'], false);
      expect(to.readAsStringSync(), 'class One {}\n');
    });

    test('place_file answers with --place\'s document (#302)', () async {
      for (final name in ['a_test.dart', 'b_test.dart']) {
        File('${temp.path}/test/$name').writeAsStringSync('');
      }
      final [placed, nowhere] = await session([
        call(1, 'place_file', {'name': 'c_test.dart'}),
        call(2, 'place_file', {'name': 'c_widget.dart', 'feature': 'lib'}),
      ]);

      expect((placed['result'] as Map)['isError'], false);
      expect((document(placed)['place'] as Map)['path'], 'test/c_test.dart');
      expect((nowhere['result'] as Map)['isError'], true);
      expect(document(nowhere)['errors'], [
        'no project file is named *_widget.dart, so the layout suggests no '
            'folder for c_widget.dart.',
      ]);
    });

    test('place_file, project_map and import_report take feature_depth (#391)',
        () async {
      for (final feature in ['auth', 'cart', 'home']) {
        Directory('${temp.path}/lib/features/$feature/data')
            .createSync(recursive: true);
        File('${temp.path}/lib/features/$feature/data/${feature}_repository'
                '.dart')
            .writeAsStringSync('');
      }
      final [placed, mapped, reported, wrong] = await session([
        call(1, 'place_file', {
          'name': 'order_repository.dart',
          'feature': 'lib/features/order',
          'feature_depth': 2,
        }),
        call(2, 'project_map', {'feature_depth': 2}),
        call(3, 'import_report', {'feature_depth': 2}),
        call(4, 'place_file',
            {'name': 'a_repository.dart', 'feature_depth': '2'}),
      ]);

      expect((placed['result'] as Map)['isError'], false);
      expect((document(placed)['place'] as Map)['path'],
          'lib/features/order/data/order_repository.dart');
      expect((document(mapped)['features'] as List).map((f) => f['name']),
          contains('lib/features/cart'));
      expect((reported['result'] as Map)['isError'], false);
      expect((wrong['result'] as Map)['isError'], true);
      expect(((wrong['result'] as Map)['content'] as List).first['text'],
          '"feature_depth" must be a whole number.');
    });

    final hasGit = () {
      try {
        return Process.runSync('git', ['--version']).exitCode == 0;
      } on ProcessException {
        return false;
      }
    }();

    test('import_report stays readable on 2,000 files (#435)', () async {
      void write(String path, String content) => File('${temp.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
      void git(List<String> args) {
        final result = Process.runSync(
            'git',
            [
              ...['-c', 'user.name=test', '-c', 'user.email=t@example.com'],
              ...['-c', 'commit.gpgsign=false', ...args],
            ],
            workingDirectory: temp.path);
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }

      // Every list past the cut: 50 cycles of two files, one of 100, and 1,800
      // files that nothing imports, each breaking a rule and coupling features.
      write('tidy_imports.yaml',
          'forbidden_imports:\n  - {from: /page_, to: /ring_}\n');
      for (var i = 0; i < 50; i++) {
        write('lib/feature_1/old_a$i.dart', "import 'old_b$i.dart';\n");
        write('lib/feature_1/old_b$i.dart', "import 'old_a$i.dart';\n");
      }
      for (var i = 0; i < 100; i++) {
        write('lib/feature_2/ring_$i.dart',
            "import 'ring_${(i + 1) % 100}.dart';\n");
      }
      for (var i = 0; i < 1800; i++) {
        write('lib/feature_${3 + i % 40}/page_$i.dart',
            "import '../feature_2/ring_${i % 100}.dart';\n");
      }
      git(['init', '-q']);
      git(['add', '-A']);
      git(['commit', '-q', '--no-verify', '-m', 'base']);
      write('lib/feature_1/new_a.dart', "import 'new_b.dart';\n");
      write('lib/feature_1/new_b.dart', "import 'new_a.dart';\n");

      final [short, full, since, narrowed, ring, wrong] = await session([
        call(1, 'import_report', {}),
        call(2, 'import_report', {'full': true}),
        call(3, 'import_report', {'since': 'HEAD'}),
        call(4, 'import_report', {
          'patterns': ['lib/feature_9/page_1766.dart'],
        }),
        call(5, 'import_report', {
          'patterns': ['lib/feature_2/ring_99.dart'],
        }),
        call(6, 'import_report', {'full': 'true'}),
      ]);
      int size(Map<String, Object?> answer) => utf8
          .encode((answer['result'] as Map)['content'][0]['text'] as String)
          .length;

      // Its mode's document, short or whole.
      expect(
          document(short),
          jsonDecode(
              run(['--report', '--format=json', '--short']).stdout as String));
      expect(document(full),
          jsonDecode(run(['--report', '--format=json']).stdout as String));

      expect(size(short), lessThan(40000));
      expect(size(full), greaterThan(500000));
      expect(document(short).containsKey('files'), isFalse);
      expect(document(short)['summary'], document(full)['summary']);
      expect(document(short)['cycles'] as List, hasLength(20));
      expect(document(short)['cyclesLeftOut'], {
        'shown': 20,
        'total': 52,
        'sizes': [100, ...List.filled(19, 2)],
        'rest': contains('"full": true'),
      });
      expect(document(short)['cuts'] as List, hasLength(20));
      expect(
          document(short)['unreachableLeftOut'], containsPair('total', 2002));
      expect((document(short)['metrics'] as Map)['couplingLeftOut'],
          containsPair('total', 40));
      expect(document(full)['files'] as List, hasLength(2005));
      expect((document(full)['cycles'] as List).first, hasLength(100));

      // The new cycle, and none of the 51 the project had.
      expect(size(since), lessThan(4000));
      expect(document(since).keys, [
        ...['schemaVersion', 'tool', 'version', 'mode', 'ok', 'changed'],
        ...['package', 'featureDepth', 'summary', 'since'],
        ...['warnings', 'errors'],
      ]);
      expect((document(since)['summary'] as Map)['cycles'], 52);
      expect((document(since)['since'] as Map)['new']['cycles'], [
        ['lib/feature_1/new_a.dart', 'lib/feature_1/new_b.dart'],
      ]);

      // A file past the cut is found by its path, as the instructions say.
      expect(document(short)['unreachable'],
          isNot(contains('lib/feature_9/page_1766.dart')));
      expect(
          document(narrowed)['unreachable'], ['lib/feature_9/page_1766.dart']);
      // Its cycle is there without it, and the note says that can happen.
      expect((document(ring)['cycles'] as List).single,
          isNot(contains('lib/feature_2/ring_99.dart')));
      expect(document(ring)['cyclesLeftOut'], {
        'shown': 1,
        'total': 1,
        'sizes': [100],
        'rest': contains('keeps the whole group a matching file is in'),
      });
      expect(wrong['result'], refused('"full" must be true or false.'));
    }, skip: hasGit ? false : 'git is not on PATH');

    group('root (#434)', () {
      /// A project of its own in the folder [name] of [temp], with an unsorted
      /// lib/main.dart and `Twin` in lib/[twin].dart.
      String project(String name, {String twin = 'twin'}) {
        final root = '${temp.path}/$name';
        Directory('$root/lib').createSync(recursive: true);
        File('$root/pubspec.yaml').writeAsStringSync('name: demo\n');
        File('$root/lib/main.dart').writeAsStringSync(unsorted);
        File('$root/lib/$twin.dart').writeAsStringSync('class Twin {}\n');
        return root;
      }

      String real(String path) => Directory(path).resolveSymbolicLinksSync();
      String mainOf(String root) =>
          File('$root/lib/main.dart').readAsStringSync();
      String text(Map<String, Object?> answer) =>
          (answer['result'] as Map)['content'][0]['text'] as String;

      test('a worktree of the repository, and no other folder outside',
          () async {
        final main = project('main', twin: 'one');
        void git(List<String> args) {
          final result = Process.runSync(
              'git',
              [
                ...['-c', 'user.name=test', '-c', 'user.email=t@example.com'],
                ...['-c', 'commit.gpgsign=false', ...args],
              ],
              workingDirectory: main);
          expect(result.exitCode, 0, reason: '${result.stderr}');
        }

        git(['init', '-q']);
        git(['commit', '-q', '--no-verify', '--allow-empty', '-m', 'first']);
        git(['worktree', 'add', '-q', '-b', 'feat', '../wt']);
        for (final name in ['gone', 'cloned', 'locked']) {
          git(['worktree', 'add', '-q', '-b', name, '../$name']);
        }
        git(['worktree', 'lock', '../locked']);
        final worktree = project('wt', twin: 'two');
        project('wt/apps/a');
        final other = project('other');
        // Removed by hand and used for something else: git still lists them,
        // and says that only the first can be pruned.
        final [gone, cloned, locked] = [
          for (final name in ['gone', 'cloned', 'locked'])
            () {
              Directory('${temp.path}/$name').deleteSync(recursive: true);
              return project(name);
            }(),
        ];
        git(['init', '-q', '../cloned']);

        final [
          sort,
          here,
          there,
          again,
          package,
          outside,
          outsideFind,
          staleGone,
          staleCloned,
          staleLocked,
        ] = await session([
          call(1, 'sort_imports', {
            'files': ['lib/main.dart'],
            'root': worktree,
          }),
          call(2, 'find_name', {
            'names': ['Twin']
          }),
          call(3, 'find_name', {
            'names': ['Twin'],
            'root': '../wt',
          }),
          call(4, 'find_name', {
            'names': ['Twin']
          }),
          call(5, 'check_imports', {'root': '../wt/apps/a'}),
          call(6, 'sort_imports', {'root': other}),
          call(7, 'find_name', {
            'names': ['Twin'],
            'root': other,
          }),
          call(8, 'sort_imports', {'root': gone}),
          call(9, 'sort_imports', {'root': cloned}),
          call(10, 'sort_imports', {'root': locked}),
        ], at: main);

        expect((sort['result'] as Map)['isError'], false);
        expect(folder(sort), real(worktree));
        expect(mainOf(worktree), sorted);
        expect(mainOf(main), unsorted);

        // Each root's own file, and nothing kept from the one before.
        expect([
          for (final found in [here, there, again])
            (document(found)['find'] as List).single['path']
        ], [
          'lib/one.dart',
          'lib/two.dart',
          'lib/one.dart'
        ]);
        expect(real(folder(here)), real(main));
        expect(folder(there), real(worktree));
        expect(folder(package), real('$worktree/apps/a'));

        for (final (answer, root) in [
          (outside, other),
          (outsideFind, other),
          (staleGone, gone),
          (staleCloned, cloned),
          (staleLocked, locked),
        ]) {
          expect((answer['result'] as Map)['isError'], true);
          expect(
              text(answer),
              allOf(
                  startsWith('"root" is ${real(root)}, which is outside'),
                  contains('/wt, or a folder inside'),
                  isNot(contains('could not be listed'))));
          expect(mainOf(root), unsorted);
        }
      }, skip: hasGit ? false : 'git is not on PATH');

      test('a package of a repository with no pubspec.yaml at its root',
          () async {
        final shop = project('repo/apps/shop');
        final [none, deps] = await session([
          call(1, 'file_deps', {
            'paths': ['lib/twin.dart']
          }),
          call(2, 'file_deps', {
            'paths': ['lib/twin.dart'],
            'root': 'apps/shop',
          }),
        ], at: '${temp.path}/repo');

        expect((none['result'] as Map)['isError'], true);
        expect((document(none)['errors'] as List).single,
            startsWith('pubspec.yaml not found in'));
        expect((none['result'] as Map)['content'][1]['text'],
            contains('Pass "root"'));
        expect((deps['result'] as Map)['isError'], false);
        expect(
            (document(deps)['deps'] as List).single['path'], 'lib/twin.dart');
        expect(folder(deps), real(shop));
      });

      test('a folder that is missing, no project, or outside is refused',
          () async {
        final main = project('main');
        final other = project('other');
        Directory('$main/docs').createSync();
        final [missing, empty, number, noProject, up, none] = await session([
          call(1, 'sort_imports', {'root': 'nope'}),
          call(2, 'sort_imports', {'root': ''}),
          call(3, 'sort_imports', {'root': 7}),
          call(4, 'sort_imports', {'root': 'docs'}),
          call(5, 'sort_imports', {'root': 'docs/../../other'}),
          call(6, 'check_imports', {'root': '.'}),
        ], at: main);

        for (final answer in [missing, empty, number, noProject, up]) {
          expect((answer['result'] as Map)['isError'], true);
        }
        expect(text(missing), '"root" is "nope", which is not a folder.');
        expect(text(empty), '"root" is "", which is not a folder.');
        expect(text(number), '"root" must be a string.');
        expect((document(noProject)['errors'] as List).single,
            'pubspec.yaml not found in ${real('$main/docs')}');
        expect(text(up), startsWith('"root" is ${real(other)}, which is out'));
        // No repository here (or no git): the refusal says why no worktree is
        // among the folders it names.
        expect(
            text(up),
            matches(r'could not be listed: '
                r'(`git worktree list` failed|git could not run): .'));
        expect(folder(none), real(main));
        expect(mainOf(main), unsorted);
        expect(mainOf(other), unsorted);
      });

      test('a link in the project does not lead out of it', () async {
        final main = project('main');
        final other = project('other');
        try {
          Link('$main/link').createSync(other);
        } on FileSystemException {
          markTestSkipped('this platform does not allow creating a link here');
          return;
        }
        final answer = (await session([
          call(1, 'sort_imports', {'root': 'link'}),
        ], at: main))
            .single;

        expect((answer['result'] as Map)['isError'], true);
        expect(
            text(answer), startsWith('"root" is ${real(other)}, which is out'));
        expect(mainOf(other), unsorted);
      });
    });

    group('the map as a resource (#308)', () {
      Map<String, Object?> read(int id, Object? uri) => {
            'jsonrpc': '2.0',
            'id': id,
            'method': 'resources/read',
            'params': {'uri': uri},
          };

      test('is listed, and read as the Markdown --map prints', () async {
        final [list, map, templates] = await session([
          {'jsonrpc': '2.0', 'id': 1, 'method': 'resources/list'},
          read(2, 'tidy-imports://map'),
          {'jsonrpc': '2.0', 'id': 3, 'method': 'resources/templates/list'},
        ]);

        final resource = ((list['result'] as Map)['resources'] as List).single;
        expect(resource['uri'], 'tidy-imports://map');
        // A client that checks the URI drops one that does not parse.
        expect(Uri.parse(resource['uri'] as String).scheme, 'tidy-imports');
        expect(resource['name'], 'map');
        expect(resource['mimeType'], 'text/markdown');
        final contents = ((map['result'] as Map)['contents'] as List).single;
        expect(contents, {
          'uri': 'tidy-imports://map',
          'mimeType': 'text/markdown',
          'text': (run(['--map']).stdout as String).trim(),
        });
        expect(contents['text'], contains('Packages: `demo` at `.`'));
        expect(templates['result'], {'resourceTemplates': isEmpty});
      });

      test('an unknown URI is an error, and the server goes on', () async {
        final answers = await session([
          read(1, 'tidy-imports://nope'),
          read(2, 7),
          {'jsonrpc': '2.0', 'id': 3, 'method': 'ping'},
        ]);

        expect(answers[0]['error'], {
          'code': -32002,
          'message': 'Unknown resource: tidy-imports://nope.',
        });
        expect((answers[1]['error'] as Map)['code'], -32602);
        expect(answers[2]['result'], isEmpty);
      });

      test('a map that cannot be made is an error with the reason', () async {
        File('${temp.path}/pubspec.yaml').deleteSync();

        final [map] = await session([read(1, 'tidy-imports://map')]);

        final error = map['error'] as Map;
        expect(error['code'], -32603);
        expect(error['message'], startsWith('pubspec.yaml not found in'));
      });
    });

    test('--mcp takes no other option', () {
      final result = run(['--mcp', '--flat']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('so it takes no other option'));
    });
  });

  group('--stdin (#80)', () {
    /// The binary as an editor runs it: [input] on stdin, stdout as bytes.
    Future<({int exitCode, List<int> stdout, String stderr})> filter(
      String path,
      List<int> input, [
      List<String> args = const [],
    ]) async {
      final process = await Process.start(
        Platform.resolvedExecutable,
        [cli, '--stdin=$path', ...args],
        workingDirectory: temp.path,
      );
      final stdout = process.stdout.expand((chunk) => chunk).toList();
      final stderr = process.stderr.transform(utf8.decoder).join();
      process.stdin.add(input);
      await process.stdin.close();
      return (
        exitCode: await process.exitCode,
        stdout: await stdout,
        stderr: await stderr,
      );
    }

    File at(String path, [String content = unsorted]) =>
        File('${temp.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(content);

    test("a sub-package's include_files take a buffer not saved yet (#326)",
        () async {
      at('packages/core/pubspec.yaml', 'name: core\n');
      at('packages/core/tidy_imports.yaml', 'include_files:\n  - ^/tool/\n');
      at('packages/core/lib/a.dart');

      const grouped = '''
// Dart imports:
import 'dart:io';

// Package imports:
import 'package:demo/z.dart';

void main() {}
''';

      final result =
          await filter('packages/core/tool/x.dart', utf8.encode(unsorted));

      expect(result.exitCode, 0, reason: result.stderr);
      expect(utf8.decode(result.stdout), grouped);

      // A package below that only core's include_files reach (#326).
      at('packages/core/tidy_imports.yaml',
          'include_files:\n  - ^/tool/\n  - ^/example/lib/\n');
      at('packages/core/example/pubspec.yaml', 'name: core_example\n');
      at('packages/core/example/tidy_imports.yaml',
          'include_files:\n  - ^/tool/\n');
      at('packages/core/example/lib/b.dart', grouped);

      final nested = await filter(
          'packages/core/example/tool/y.dart', utf8.encode(unsorted));

      expect(nested.exitCode, 0, reason: nested.stderr);
      expect(utf8.decode(nested.stdout), grouped);
    });

    test('a directive that never ends is an error, the buffer echoed (#160)',
        () async {
      const typing = "import 'package:b/b.dart';\nimport 'dart:io'\n\n"
          "void main() {\n  print('hi');\n  exit(0);\n}\n";
      final file = libFile('main.dart')..writeAsStringSync(typing);

      final result = await filter('lib/main.dart', utf8.encode(typing));

      expect(result.exitCode, 1);
      expect(utf8.decode(result.stdout), typing);
      expect(result.stderr, contains('line 2 never ends'));

      final run_ = run(['--exit-if-changed']);
      expect(run_.exitCode, 1);
      expect(run_.stderr,
          contains('Error: /lib/main.dart: the directive on line 2'));
      // The file was read: it is counted apart from those that were not.
      expect(run_.stderr, contains('1 file(s) have a directive that never'));
      expect(run_.stderr, isNot(contains('could not be read or written')));
      expect(run().exitCode, 1);
      expect(file.readAsStringSync(), typing);
    });

    test('sorts the buffer to stdout and writes nothing', () async {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\ntidy_imports:\n  emojiz: true\n');
      final saved = libFile('main.dart')..writeAsStringSync('// saved\n');

      for (final (path, args) in [
        ('lib/main.dart', const <String>[]),
        // Not saved yet, named the way an editor names it; --dry-run is moot.
        ('${temp.path}/lib/new.dart', ['--dry-run']),
      ]) {
        final result = await filter(path, utf8.encode(unsorted), args);

        expect(result.exitCode, 0, reason: result.stderr);
        expect(utf8.decode(result.stdout), sorted, reason: path);
        expect(result.stderr, contains('Warning:'),
            reason: 'a config warning goes to stderr, never into the file');
      }
      expect(saved.readAsStringSync(), '// saved\n');
      expect(libFile('new.dart').existsSync(), isFalse);
    });

    test('a path through a link above the project is still in it (#104)',
        () async {
      final outer = Directory.systemTemp.createTempSync('tidy_imports_alias_');
      addTearDown(() => outer.deleteSync(recursive: true));
      final alias = '${outer.path}/project';
      try {
        Link(alias).createSync(temp.path);
      } on FileSystemException {
        markTestSkipped('Windows only lets a developer-mode shell make a link');
        return;
      }
      libFile('main.dart').writeAsStringSync(unsorted);

      final result =
          await filter('$alias/lib/main.dart', utf8.encode(unsorted));

      expect(result.exitCode, 0, reason: result.stderr);
      expect(utf8.decode(result.stdout), sorted);
      // A file argument named that way is the same file, not a pattern.
      final check = run(['--exit-if-changed', '$alias/lib/main.dart']);
      expect(check.exitCode, 1);
      expect(check.stdout, contains('Needs sorting'));
    });

    test('echoes a file the run leaves alone, byte for byte', () async {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo
tidy_imports:
  ignored_files:
    - \\.g\\.dart\$
''');
      at('packages/app/pubspec.yaml', 'name: app\n');
      final input = utf8.encode(unsorted.replaceAll('\n', '\r\n').trim());

      for (final path in [
        'lib/model.g.dart',
        'tool/build.dart',
        'packages/app/build/out.dart',
        '../elsewhere/main.dart',
      ]) {
        final result = await filter(path, input);

        expect(result.exitCode, 0, reason: '$path: ${result.stderr}');
        expect(result.stdout, input, reason: path);
      }

      final generated =
          utf8.encode('// GENERATED CODE - DO NOT MODIFY BY HAND\n\n$unsorted');
      expect((await filter('lib/gen.dart', generated)).stdout, generated);

      // What the sort loop does with a file it cannot read: leave it, fail.
      final notUtf8 = [...latin1.encode('// café\n'), ...utf8.encode(unsorted)];
      final unreadable = await filter('lib/main.dart', notUtf8);
      expect(unreadable.exitCode, 1);
      expect(unreadable.stdout, notUtf8);
      expect(unreadable.stderr, contains('could not read lib/main.dart'));
    });

    test('the path decides the package, lib/ and relative_imports', () async {
      File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\ntidy_imports:\n  relative_imports: true\n',
      );
      at('packages/core/pubspec.yaml', 'name: core\n');
      String buffer(String package) =>
          "import 'package:$package/src/b.dart';\n\nvoid main() {}\n";

      for (final (path, package, uri) in [
        ('lib/src/a.dart', 'demo', "'b.dart'"),
        ('packages/core/lib/a.dart', 'core', "'src/b.dart'"),
        ('test/a_test.dart', 'demo', "'package:demo/src/b.dart'"),
      ]) {
        final result = await filter(path, utf8.encode(buffer(package)));

        expect(result.exitCode, 0, reason: result.stderr);
        expect(utf8.decode(result.stdout), contains('import $uri;'),
            reason: path);
      }
    });

    test('keeps a byte order mark, CRLF and the last line as a run does',
        () async {
      final input = [
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode(unsorted.replaceAll('\n', '\r\n').trim()),
      ];
      final file = libFile('main.dart')..writeAsBytesSync(input);

      final result = await filter('lib/main.dart', input);
      expect(file.readAsBytesSync(), input);
      expect(run().exitCode, 0);

      expect(result.stdout, isNot(input));
      expect(result.stdout, file.readAsBytesSync());
      expect(
          (await filter('lib/main.dart', result.stdout)).stdout, result.stdout);
    });

    test('a mode or a pass that is not a filter is an error', () {
      libFile('a.dart').writeAsStringSync(unsorted);

      for (final extra in [
        ['lib/a.dart'],
        ['--report'],
        ['--doctor'],
        ['--exit-if-changed'],
        ['--sort-pubspec'],
        ['--remove-unused'],
        // Legal with --dry-run, which --stdin accepts: still refused.
        ['--dry-run', '--diff'],
        ['--dry-run', '--format=github'],
        // Its output is the file, never a document (#135).
        ['--format=json'],
      ]) {
        final result = run(['--stdin=lib/a.dart', ...extra]);

        expect(result.exitCode, 1, reason: '$extra');
        expect(result.stderr, startsWith('Error: --stdin'), reason: '$extra');
        expect(result.stdout, isEmpty, reason: '$extra');
      }
      expect(libFile('a.dart').readAsStringSync(), unsorted);
    });

    test('a workspace member outside packages/ is sorted, not echoed (#79)',
        () async {
      at('pubspec.yaml', 'name: demo\nworkspace:\n  - apps/mobile\n');
      at('apps/mobile/pubspec.yaml', 'name: mobile\n');

      final result =
          await filter('apps/mobile/lib/a.dart', utf8.encode(unsorted));

      expect(result.exitCode, 0, reason: result.stderr);
      // Its own package, so `package:demo/` is another package's import.
      expect(utf8.decode(result.stdout),
          sorted.replaceFirst('// Project imports:', '// Package imports:'));
    });

    test('walks() agrees with the walk', () {
      const include = [r'^/apps/', r'^/build/'];
      const members = ['tools/cli', 'packages/app/example'];
      for (final package in [
        'packages/app',
        'packages/app/example',
        'tools/cli',
        'apps/web',
        'test/fixtures/app',
      ]) {
        at('$package/pubspec.yaml', 'name: app\n');
      }
      final paths = [
        'lib/a.dart',
        'lib/src/build/b.dart',
        'lib/.cache/c.dart',
        'lib/notes.txt',
        'packages/app/lib/d.dart',
        'packages/app/build/e.dart',
        'packages/app/tool/f.dart',
        'tool/g.dart',
        'apps/h.dart',
        'build/i.dart',
        // A sub-package's own walk (#152), a member's and a nested one's too.
        'packages/app/a.dart',
        'packages/app/example/lib/j.dart',
        'packages/app/example/tool/k.dart',
        'tools/cli/bin/l.dart',
        'tools/cli/web/m.dart',
        'test/fixtures/app/test/n.dart',
        'test/fixtures/app/example/o.dart',
        // include_files takes what it names, a package's tool/ too.
        'apps/web/tool/p.dart',
      ];
      for (final path in paths) {
        at(path);
      }
      try {
        Link('${temp.path}/lib/link.dart').createSync('a.dart');
        paths.add('lib/link.dart');
      } on FileSystemException {
        // Windows only lets an elevated or developer-mode shell make a link.
      }
      final root = files.toPosix(temp.path);
      final found = {
        for (final key in files
            .dartFiles(temp.path, [], includeFiles: include, members: members)
            .keys)
          files.toPosix(key).substring(root.length + 1),
      };

      for (final path in paths) {
        expect(
          files.walks(temp.path, path, includeFiles: include, members: members),
          found.contains(path),
          reason: path,
        );
      }
      expect(files.walks(temp.path, 'lib/not/saved.dart'), isTrue);
      expect(
        found,
        containsAll([
          'packages/app/example/lib/j.dart',
          'tools/cli/bin/l.dart',
          'test/fixtures/app/test/n.dart',
          'apps/web/tool/p.dart',
        ]),
      );
      for (final path in [
        'packages/app/tool/f.dart',
        'packages/app/a.dart',
        'packages/app/example/tool/k.dart',
        'tools/cli/web/m.dart',
        'test/fixtures/app/example/o.dart',
      ]) {
        expect(found, isNot(contains(path)));
      }
    });
  });

  group('--move (#106)', () {
    File at(String path, [String? content]) {
      final file = File('${temp.path}/$path');
      if (content != null) {
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
      }
      return file;
    }

    test('moves the file and rewrites what points at it, in its own form', () {
      at('lib/features/auth/user.dart',
          "import '../../core/json.dart';\n\nclass User {}\n");
      at('lib/core/json.dart', 'class Json {}\n');
      at('lib/features/auth/login.dart',
          "import 'user.dart';\n\nvoid login() {}\n");
      at('lib/platform.dart',
          "import 'stub.dart'\n    if (dart.library.io) 'features/auth/user.dart';\n");
      // A byte order mark and CRLF survive the rewrite.
      at('test/user_test.dart', '').writeAsBytesSync([
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode("import 'package:demo/features/auth/user.dart';\r\n"
            '\r\nvoid main() {}\r\n'),
      ]);
      // Untouched by the move, so left unsorted.
      at('lib/other.dart', unsorted);

      final result =
          run(['--move', 'lib/features/auth/user.dart', 'lib/core/user.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/features/auth/user.dart').existsSync(), isFalse);
      expect(at('lib/core/user.dart').readAsStringSync(),
          "// Project imports:\nimport 'json.dart';\n\nclass User {}\n");
      expect(at('lib/features/auth/login.dart').readAsStringSync(),
          "// Project imports:\nimport '../../core/user.dart';\n\nvoid login() {}\n");
      expect(
          at('lib/platform.dart').readAsStringSync(),
          "// Project imports:\nimport 'stub.dart'\n"
          "    if (dart.library.io) 'core/user.dart';\n");
      expect(
        at('test/user_test.dart').readAsBytesSync(),
        [
          0xEF, 0xBB, 0xBF, //
          ...utf8.encode("// Project imports:\r\n"
              "import 'package:demo/core/user.dart';\r\n"
              '\r\nvoid main() {}\r\n'),
        ],
      );
      expect(at('lib/other.dart').readAsStringSync(), unsorted);
      expect(result.stdout, contains('Rewrote lib/features/auth/login.dart'));
      expect(result.stdout, contains('rewrote 3 files that point at it'));
    });

    test('rewrites a part and its part of, the generated one unsorted', () {
      at('lib/model.dart', "import 'dart:io';\n\npart 'gen/model.g.dart';\n");
      const generated = '// GENERATED CODE - DO NOT MODIFY BY HAND\n\n'
          "part of '../model.dart';\n";
      at('lib/gen/model.g.dart', generated);

      final result = run(['--move', 'lib/model.dart', 'lib/src/model.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/src/model.dart').readAsStringSync(),
          contains("part '../gen/model.g.dart';"));
      expect(at('lib/gen/model.g.dart').readAsStringSync(),
          generated.replaceFirst("'../model.dart'", "'../src/model.dart'"));
    });

    test('takes the parts in its folder along, built or not (#279)', () {
      const item = "part 'item.g.dart';\npart 'item.freezed.dart';\n\n"
          'class Item {}\n';
      at('lib/shop/cart/item.dart', item);
      const generated = '// GENERATED CODE - DO NOT MODIFY BY HAND\n\n'
          "part of 'item.dart';\n";
      at('lib/shop/cart/item.g.dart', generated);
      // item.freezed.dart is not generated yet.

      final result =
          run(['--move', 'lib/shop/cart/item.dart', 'lib/checkout/item.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/checkout/item.dart').readAsStringSync(), item);
      expect(at('lib/checkout/item.g.dart').readAsStringSync(), generated);
      expect(at('lib/shop/cart/item.g.dart').existsSync(), isFalse);
      // The folders it emptied go, lib/ stays (#283).
      expect(Directory('${temp.path}/lib/shop').existsSync(), isFalse);
      expect(Directory('${temp.path}/lib').existsSync(), isTrue);
      expect(
          result.stdout,
          contains(
              'Moved lib/shop/cart/item.g.dart to lib/checkout/item.g.dart'));
      // The summary names the move asked for.
      expect(
          result.stdout,
          contains('Moved lib/shop/cart/item.dart to lib/checkout/item.dart '
              'and rewrote 0 files'));

      // A rename in its folder leaves the part, and aims its part of.
      final renamed =
          run(['--move', 'lib/checkout/item.dart', 'lib/checkout/line.dart']);

      expect(renamed.exitCode, 0, reason: '${renamed.stderr}');
      expect(at('lib/checkout/line.dart').readAsStringSync(), item);
      expect(at('lib/checkout/item.g.dart').readAsStringSync(),
          generated.replaceFirst("'item.dart'", "'line.dart'"));
    });

    test('--dry-run writes nothing; --diff shows the rename', () {
      at('lib/a.dart', 'class A {}\n');
      at('lib/b.dart', "import 'a.dart';\n");

      final result = run(
          ['--move', 'lib/a.dart', 'lib/src/a.dart', '--dry-run', '--diff']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Would rewrite lib/b.dart'));
      expect(
        result.stdout,
        contains("-import 'a.dart';\n"
            '+// Project imports:\n'
            "+import 'src/a.dart';\n"),
      );
      expect(
        result.stdout,
        endsWith('diff --git a/lib/a.dart b/lib/src/a.dart\n'
            'rename from lib/a.dart\n'
            'rename to lib/src/a.dart\n'),
      );
      expect(at('lib/a.dart').readAsStringSync(), 'class A {}\n');
      expect(at('lib/b.dart').readAsStringSync(), "import 'a.dart';\n");
      expect(Directory('${temp.path}/lib/src').existsSync(), isFalse);
    });

    test('refuses with one error line and writes nothing', () {
      at('lib/a.dart', 'class A {}\n');
      at('lib/b.dart', "import 'a.dart';\n");
      at('lib/notes.txt', 'notes\n');
      at('tool/t.dart', 'void main() {}\n');
      final outside = Directory.systemTemp.createTempSync('tidy_outside_');
      addTearDown(() => outside.deleteSync(recursive: true));
      Link('${temp.path}/lib/out').createSync(outside.path);

      for (final (args, says) in [
        (['lib/a.dart', 'lib/b.dart'], 'lib/b.dart already exists'),
        (['lib/a.dart', 'lib/out/a.dart'], 'goes through a link'),
        (['lib/a.dart', 'lib/.gen/a.dart'], 'a hidden folder'),
        (['lib/a.dart', '../a.dart'], '../a.dart is outside it'),
        (['../x/a.dart', 'lib/c.dart'], '../x/a.dart is outside it'),
        (['lib/notes.txt', 'lib/c.dart'], 'lib/notes.txt is not one'),
        (['tool/t.dart', 'lib/c.dart'], 'tool/t.dart is not one'),
        (['lib/gone.dart', 'lib/c.dart'], 'lib/gone.dart does not exist'),
        (['lib/a.dart', 'lib/c.txt'], 'lib/c.txt does not end in .dart'),
        (
          ['lib/a.dart', 'tool/a.dart'],
          'lib/b.dart would import tool/a.dart, which is outside every lib/',
        ),
        (['lib/a.dart'], 'takes two paths'),
      ]) {
        final result = run(['--move', ...args]);

        expect(result.exitCode, 1, reason: '$args');
        expect(result.stderr, startsWith('Error: '), reason: '$args');
        expect(result.stderr, contains(says), reason: '$args');
        expect((result.stderr as String).trim().split('\n'), hasLength(1),
            reason: '$args');
      }
      expect(at('lib/a.dart').readAsStringSync(), 'class A {}\n');
      expect(at('lib/b.dart').readAsStringSync(), "import 'a.dart';\n");
      expect(at('lib/c.dart').existsSync(), isFalse);
      expect(outside.listSync(), isEmpty, reason: 'nothing left the project');
    });

    test('refuses a file it cannot write before it moves anything', () {
      at('lib/a.dart', 'class A {}\n');
      at('lib/b.dart', "import 'a.dart';\n");
      final locked = at('lib/c.dart', "import 'a.dart';\n");
      Process.runSync('chmod', ['444', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['644', locked.path]));
      try {
        locked.openSync(mode: FileMode.append).closeSync();
        markTestSkipped('chmod 444 does not stop this user from writing');
        return;
      } on FileSystemException {
        // Read-only, as the test needs.
      }

      // A dry run checks too, and refuses what the run would (#282).
      final dry = run(['--move', 'lib/a.dart', 'lib/d/a.dart', '--dry-run']);

      expect(dry.exitCode, 1);
      expect(dry.stderr, startsWith('Error: could not write lib/c.dart'));

      final result = run(['--move', 'lib/a.dart', 'lib/d/a.dart']);

      expect(result.exitCode, 1);
      expect(result.stderr, startsWith('Error: could not write lib/c.dart'));
      expect(result.stderr, contains('nothing was moved'));
      expect(at('lib/a.dart').readAsStringSync(), 'class A {}\n');
      expect(at('lib/d/a.dart').existsSync(), isFalse);
      expect(at('lib/b.dart').readAsStringSync(), "import 'a.dart';\n",
          reason: 'the rename and the first rewrites ran before the write '
              'that failed, and left the tree half moved');
    }, skip: Platform.isWindows ? 'chmod is POSIX' : false);

    test('a dry run refuses a rename the move would fail (#339)', () {
      at('lib/a.dart', 'class A {}\n');
      at('lib/b.dart', "import 'a.dart';\n");
      at('lib/f/y.dart', 'class Y {}\n');
      // A folder's time changes when anything is made in it, even if it is
      // removed again.
      final lib = Directory('${temp.path}/lib');
      String tree() => [
            lib.statSync().modified,
            for (final entity
                in lib.listSync(recursive: true)
                  ..sort((a, b) => a.path.compareTo(b.path)))
              '${entity.path} ${entity.statSync().modified} '
                  '${entity is File ? entity.readAsBytesSync() : ''}',
          ].join('\n');
      final before = tree();

      for (final args in [
        ['lib/b.dart', 'lib/n/b.dart'],
        ['lib/f', 'lib/n/f'],
      ]) {
        final ok = run(['--move', ...args, '--dry-run']);

        expect(ok.exitCode, 0, reason: '$args ${ok.stderr}');
      }
      expect(tree(), before, reason: 'the check reads, it writes nothing');

      for (final args in [
        ['lib/b.dart', 'lib/a.dart/b.dart'],
        ['--dry-run', 'lib/b.dart', 'lib/a.dart/b.dart'],
      ]) {
        final result = run(['--move', ...args]);

        expect(result.exitCode, 1, reason: '$args');
        expect(result.stderr,
            startsWith('Error: could not move lib/b.dart to lib/a.dart/b.dart'),
            reason: '$args');
      }
      expect(at('lib/b.dart').existsSync(), isTrue);
    });

    test('a dry run refuses a folder the rename cannot write (#339)', () {
      at('lib/ro/x.dart', 'class X {}\n');
      at('lib/c.dart', "import 'ro/x.dart';\n");
      final locked = Directory('${temp.path}/lib/ro');
      Process.runSync('chmod', ['555', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));
      try {
        File('${locked.path}/probe').createSync();
        markTestSkipped('chmod 555 does not stop this user from writing');
        return;
      } on FileSystemException {
        // Read-only, as the test needs.
      }

      // A folder moved to another parent: its `..` entry changes.
      for (final (args, says) in [
        (['lib/ro/x.dart', 'lib/x.dart'], 'lib/ro/x.dart to lib/x.dart'),
        (['lib/ro', 'lib/sub/ro'], 'lib/ro to lib/sub/ro'),
      ]) {
        for (final dry in [false, true]) {
          final result = run(['--move', ...args, if (dry) '--dry-run']);

          expect(result.exitCode, 1, reason: '$args $dry');
          expect(result.stderr, startsWith('Error: could not move $says'),
              reason: '$args $dry');
        }
      }
      expect(at('lib/c.dart').readAsStringSync(), "import 'ro/x.dart';\n");
      expect(Directory('${temp.path}/lib/sub').existsSync(), isFalse);
    }, skip: Platform.isWindows ? 'chmod is POSIX' : false);

    test('a folder it cannot list is one error line (#337)', () {
      at('tool/x/t.dart', 'void t() {}\n');
      final locked = Directory('${temp.path}/tool/x/secret')..createSync();
      Process.runSync('chmod', ['000', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));

      final result = run(['--move', 'tool/x', 'tool/y', '--format=json']);

      expect(result.exitCode, 1, reason: '${result.stderr}');
      expect(result.stderr, startsWith('Error: could not list /tool/x/secret'));
      expect((result.stderr as String).trim().split('\n'), hasLength(1));
      final document = jsonDecode(result.stdout as String) as Map;
      expect((document['errors'] as List).single,
          startsWith('could not list /tool/x/secret'));
      expect(at('tool/x/t.dart').existsSync(), isTrue);
    },
        // Windows has no chmod, and root lists a 000 directory anyway.
        skip: Platform.isWindows ||
            Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

    test('moves a folder with all it holds, each file rewritten once (#140)',
        () {
      at('lib/features/auth/user.dart',
          "import '../../core/json.dart';\nimport 'widgets/button.dart';\n");
      at('lib/features/auth/widgets/button.dart', "import '../user.dart';\n");
      at('lib/features/auth/logo.png', 'png');
      // Its part is not generated yet, and build_runner writes it beside it.
      at('lib/features/auth/model.dart', "part 'model.g.dart';\n");
      at('lib/core/json.dart', 'class Json {}\n');
      at('lib/home.dart', "import 'features/auth/widgets/button.dart';\n");

      final preview = run([
        '--move',
        'lib/features/auth',
        'lib/features/account',
        '--dry-run',
        '--diff',
      ]);

      expect(preview.exitCode, 0, reason: '${preview.stderr}');
      expect(
        preview.stdout,
        endsWith('diff --git a/lib/features/auth/logo.png '
            'b/lib/features/account/logo.png\n'
            'rename from lib/features/auth/logo.png\n'
            'rename to lib/features/account/logo.png\n'),
      );
      expect(at('lib/features/auth/logo.png').existsSync(), isTrue);

      final result =
          run(['--move', 'lib/features/auth', 'lib/features/account']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(Directory('${temp.path}/lib/features/auth').existsSync(), isFalse);
      expect(at('lib/features/account/logo.png').readAsStringSync(), 'png');
      expect(
          at('lib/features/account/user.dart').readAsStringSync(),
          "// Project imports:\nimport '../../core/json.dart';\n"
          "import 'widgets/button.dart';\n");
      expect(at('lib/features/account/widgets/button.dart').readAsStringSync(),
          "// Project imports:\nimport '../user.dart';\n");
      expect(at('lib/features/account/model.dart').readAsStringSync(),
          "part 'model.g.dart';\n");
      expect(at('lib/home.dart').readAsStringSync(),
          "// Project imports:\nimport 'features/account/widgets/button.dart';\n");
      expect(
          result.stdout,
          contains('Moved lib/features/auth to lib/features/account and '
              'rewrote 1 file that points at it'));
    });

    test(
        '--moves takes one pair a line, and aims an import between two at '
        'once (#140)', () {
      at('lib/cart/promo.dart',
          "// Project imports:\nimport '../home/price.dart';\n");
      at('lib/home/price.dart', 'class Price {}\n');
      at('lib/checkout/pay.dart',
          "// Project imports:\nimport '../cart/promo.dart';\n");
      at(
          'moves.txt',
          '# cart -> checkout\n'
              'lib/cart/promo.dart   lib/checkout/promo.dart\n'
              '\n'
              'lib/home/price.dart lib/core/price.dart  # shared\n'
              // As --report prints it (#285).
              '┃       dart run tidy_imports --move lib/x/a.dart lib/y/a.dart\n'
              '┃\n');
      at('lib/x/a.dart', 'class A {}\n');

      final result = run(['--moves', 'moves.txt']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/checkout/promo.dart').readAsStringSync(),
          "// Project imports:\nimport '../core/price.dart';\n");
      expect(at('lib/checkout/pay.dart').readAsStringSync(),
          "// Project imports:\nimport 'promo.dart';\n");
      expect(at('lib/cart/promo.dart').existsSync(), isFalse);
      expect(at('lib/home/price.dart').existsSync(), isFalse);
      // The folders the batch emptied go; one that holds anything stays.
      expect(Directory('${temp.path}/lib/cart').existsSync(), isFalse);
      expect(Directory('${temp.path}/lib/home').existsSync(), isFalse);
      expect(at('lib/checkout/pay.dart').existsSync(), isTrue);
      expect(at('lib/y/a.dart').existsSync(), isTrue);
      expect(result.stdout, contains('Moved 3 paths and rewrote 1 file'));
    });

    test('refuses a batch it cannot make whole, and writes nothing (#140)', () {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo\n'
          'tidy_imports:\n'
          '  forbidden_imports:\n'
          '    - {from: /domain/, to: /data/}\n');
      at('lib/domain/user.dart', "import '../shared/dto.dart';\n");
      at('lib/shared/dto.dart', 'class Dto {}\n');
      // Breaks the rule already, so a move that keeps it is not refused.
      at('lib/domain/old.dart', "import '../data/legacy.dart';\n");
      at('lib/data/legacy.dart', 'class Legacy {}\n');
      at('lib/a.dart', "import 'gone.dart';\n");
      at('lib/b.dart', "import 'a.dart';\n");
      at('packages/core/pubspec.yaml', 'name: core\n');
      at('packages/core/lib/core.dart', 'class Core {}\n');
      at('assets/logo.png', 'png');
      at('overlap.txt',
          'lib/domain lib/model\nlib/domain/user.dart lib/u.dart\n');
      at('bad.txt', '# from to\nlib/a.dart lib/c.dart lib/d.dart\n');

      for (final (args, says) in [
        (['--move', 'lib/domain', 'lib/domain/x'], 'is inside lib/domain'),
        (['--move', 'packages/core', 'packages/base'], 'move a package'),
        (['--move', 'assets', 'res'], 'assets holds no Dart file'),
        (
          ['--move', 'lib/shared/dto.dart', 'packages/core/lib/dto.dart'],
          'lib/shared/dto.dart is in package demo, and '
              'packages/core/lib/dto.dart would be in package core',
        ),
        (['--moves', 'overlap.txt'], 'lib/domain/user.dart is inside'),
        (
          ['--moves', 'bad.txt'],
          'bad.txt:2 holds 3 words, and a --moves line holds two paths split '
              'by spaces, <from> <to>: lib/a.dart lib/c.dart lib/d.dart',
        ),
        (
          ['--move', 'lib/shared/dto.dart', 'lib/data/dto.dart'],
          'lib/domain/user.dart → lib/data/dto.dart would break a '
              'forbidden_imports rule',
        ),
        (
          ['--move', 'lib/b.dart', 'lib/gone.dart'],
          'lib/a.dart → lib/gone.dart → lib/a.dart would be an import cycle',
        ),
      ]) {
        final result = run(args);

        expect(result.exitCode, 1, reason: '$args');
        expect(result.stderr, startsWith('Error: '), reason: '$args');
        expect(result.stderr, contains(says), reason: '$args');
        expect((result.stderr as String).trim().split('\n'), hasLength(1),
            reason: '$args');
      }
      expect(at('lib/domain/user.dart').existsSync(), isTrue);
      expect(at('lib/shared/dto.dart').existsSync(), isTrue);
      expect(at('lib/b.dart').existsSync(), isTrue);
      expect(Directory('${temp.path}/packages/base').existsSync(), isFalse);

      final kept = run(['--move', 'lib/domain/old.dart', 'lib/domain/v1.dart']);

      expect(kept.exitCode, 0, reason: '${kept.stderr}');
    });

    test('a rename that fails puts back the ones before it (#140)', () {
      at('lib/a.dart', 'class A {}\n');
      at('lib/locked/b.dart', 'class B {}\n');
      final locked = Directory('${temp.path}/lib/locked');
      Process.runSync('chmod', ['555', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));
      try {
        File('${locked.path}/probe').createSync();
        markTestSkipped('chmod 555 does not stop this user from writing');
        return;
      } on FileSystemException {
        // Read-only, as the test needs.
      }
      at('moves.txt',
          'lib/a.dart lib/x/y/a.dart\nlib/locked/b.dart lib/b.dart\n');

      final result = run(['--moves', 'moves.txt']);

      expect(result.exitCode, 1);
      expect(result.stderr,
          startsWith('Error: could not move lib/locked/b.dart to lib/b.dart'));
      expect(at('lib/a.dart').readAsStringSync(), 'class A {}\n');
      // The folders made for the first move go too, or a later move to
      // lib/x is refused as existing (#240).
      expect(Directory('${temp.path}/lib/x').existsSync(), isFalse);

      // One move: the folder made for <to> before its own rename failed.
      final single = run(['--move', 'lib/locked/b.dart', 'lib/new/b.dart']);

      expect(single.exitCode, 1);
      expect(Directory('${temp.path}/lib/new').existsSync(), isFalse);

      // A folder that was there stays, empty or not: only those it made go.
      final kept = Directory('${temp.path}/lib/kept')..createSync();
      expect(
          run(['--move', 'lib/locked/b.dart', 'lib/kept/new/b.dart']).exitCode,
          1);
      expect(kept.existsSync(), isTrue);
      expect(Directory('${kept.path}/new').existsSync(), isFalse);
    }, skip: Platform.isWindows ? 'chmod is POSIX' : false);
  });

  group('--where (#137)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // A workspace member whose package name is not its folder's.
    setUp(() {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nworkspace:\n  - packages/core\n');
      write('packages/core/pubspec.yaml', 'name: shop_core\n');
      write('packages/core/lib/src/cart/cart.dart', 'class Cart {}\n');
      write('lib/core/user.dart', 'class User {}\n');
      write('lib/core/session.dart', "import 'user.dart';\n");
      write('lib/features/auth/login.dart',
          "import '../../core/session.dart';\n");
      write('test/user_test.dart', "import 'package:demo/core/user.dart';\n");
    });

    test('a package: URI names its file and member package', () {
      final result = run(['--where', 'package:shop_core/src/cart/cart.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout,
          'packages/core/lib/src/cart/cart.dart  (shop_core, member packages/core)\n');
    });

    test('a URI written in --from names its file', () {
      final result = run([
        '--where',
        '../../core/user.dart',
        '--from',
        'lib/features/auth/login.dart',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'lib/core/user.dart  (demo)\n');
    });

    test('a package: URI and --from give the directive too (#265)', () {
      List<String> where(String query, [List<String> more = const []]) =>
          ['--where', query, '--from', 'lib/features/auth/login.dart', ...more];

      final result = run(where('package:demo/core/user.dart'));

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, "import '../../core/user.dart';\n");
      // A URI written in the file names it, with the directive in JSON.
      final json = jsonDecode(
          run(where('../../core/user.dart', ['--format=json'])).stdout
              as String) as Map;
      expect(json['where'],
          containsPair('directive', "import '../../core/user.dart';"));
    });

    test('a path is answered with its package: URI', () {
      expect(run(['--where', 'lib/core/user.dart']).stdout,
          'package:demo/core/user.dart  (demo)\n');
      expect(run(['--where', 'test/user_test.dart']).stdout,
          contains('has no package: URI'));
    });

    test('from lib/, a file outside every lib/ is an error (#278)', () {
      write('tool/t.dart', 'void main() {}\n');

      final result =
          run(['--where', 'tool/t.dart', '--from', 'lib/core/user.dart']);

      expect(result.exitCode, 1);
      expect(result.stderr,
          startsWith('Error: tool/t.dart is outside every lib/, so no import'));
      expect(
          run(['--where', 'tool/t.dart', '--from', 'test/user_test.dart'])
              .stdout,
          "import '../tool/t.dart';\n");
    });

    test('a path and --from give the directive to paste', () {
      List<String> where(String path, String from,
              [List<String> more = const []]) =>
          [
            '--where',
            path,
            '--from',
            from,
            ...more,
          ];

      // What the project writes from features/auth to core: relative.
      expect(
          run(where('lib/core/user.dart', 'lib/features/auth/login.dart'))
              .stdout,
          "import '../../core/user.dart';\n");
      expect(
          run(where('lib/core/user.dart', 'lib/features/auth/login.dart',
              ['--package-imports'])).stdout,
          "import 'package:demo/core/user.dart';\n");
      // test/ reaches lib/ by package: only, and another package's lib/ too.
      expect(run(where('lib/core/user.dart', 'test/user_test.dart')).stdout,
          "import 'package:demo/core/user.dart';\n");
      expect(
          run(where(
                  'packages/core/lib/src/cart/cart.dart', 'lib/core/user.dart'))
              .stdout,
          "import 'package:shop_core/src/cart/cart.dart';\n");
    });

    test('the config of the package --from is in decides the form (#232)', () {
      write('packages/core/pubspec.yaml',
          'name: shop_core\ntidy_imports:\n  package_imports: true\n');
      write('packages/core/lib/src/user.dart', 'class User {}\n');
      List<String> where([List<String> more = const []]) => [
            '--where',
            'packages/core/lib/src/user.dart',
            '--from',
            'packages/core/lib/src/cart/cart.dart',
            ...more,
          ];

      // The sort writes package: in that file, though the root leans relative.
      expect(
          run(where()).stdout, "import 'package:shop_core/src/user.dart';\n");
      expect(run(where(['--relative-imports'])).stdout,
          "import '../user.dart';\n");
      expect(
          run(where(['--ignore-config'])).stdout, "import '../user.dart';\n");
    });

    test('a problem in that config is said, as a sort says it (#269)', () {
      write('packages/core/pubspec.yaml',
          'name: shop_core\ntidy_imports:\n  no_such_key: true\n');
      final args = [
        '--where',
        'lib/core/user.dart',
        '--from',
        'packages/core/lib/src/cart/cart.dart',
      ];

      final warned = run(args);
      expect(warned.exitCode, 0, reason: '${warned.stderr}');
      expect(warned.stderr,
          contains('Warning: packages/core: unknown option `no_such_key`'));

      final strict = run([...args, '--strict-config']);
      expect(strict.exitCode, 1);
      expect(strict.stdout, isEmpty);
      expect(strict.stderr, contains('Refusing to run under --strict-config'));
    });

    test('with no import between the two folders, the project decides', () {
      write('lib/core/session.dart', "import 'package:demo/core/user.dart';\n");
      write('lib/features/auth/login.dart',
          "import 'package:demo/core/session.dart';\n");
      write('lib/features/cart/cart.dart', '');

      expect(
          run([
            '--where',
            'lib/core/user.dart',
            '--from',
            'lib/features/cart/cart.dart',
          ]).stdout,
          "import 'package:demo/core/user.dart';\n");
    });

    test('answers in the --format=json envelope', () {
      final result = run([
        '--where',
        'lib/core/user.dart',
        '--from',
        'lib/features/auth/login.dart',
        '--format=json',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'where');
      expect(json['changed'], isEmpty);
      expect(json['where'], {
        'path': 'lib/core/user.dart',
        'uri': 'package:demo/core/user.dart',
        'package': 'demo',
        'member': null,
        'directive': "import '../../core/user.dart';",
      });
    });

    for (final (args, error) in [
      (
        ['--where', 'package:shop_core/src/cart/carts.dart'],
        'Error: package:shop_core/src/cart/carts.dart names no Dart file in '
            'the project. The closest is packages/core/lib/src/cart/cart.dart.',
      ),
      (
        ['--where', 'package:http/http.dart'],
        'Error: package:http/http.dart is in package:http, which is not a '
            'package of this project.',
      ),
      // A folder read as a file gave '../core/user.dart', wrong in it (#247).
      for (final folder in ['lib/features/auth', 'lib/features/new/'])
        (
          ['--where', 'lib/core/user.dart', '--from', folder],
          'Error: --from takes a file, and $folder is a folder.',
        ),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains(error));
      });
    }
  });

  group('--find (#296)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // A workspace member, a part, a barrel that shows one name, and a name
    // declared twice, in comments and strings too. `pub get` ran, and the
    // project has no dependency: no warning says otherwise (#313).
    setUp(() {
      write('.dart_tool/package_config.json',
          '{"configVersion": 2, "packages": []}');
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nworkspace:\n  - packages/core\n');
      write('packages/core/pubspec.yaml', 'name: shop_core\n');
      write('packages/core/lib/src/cart.dart',
          '/// Not a class User {}.\nsealed class Cart {}\n');
      write(
          'lib/features/auth/data/user_repository.dart',
          "part 'user_repository.g.dart';\n"
              '\n'
              '// class UserDto {}\n'
              'abstract class UserRepository {}\n');
      write('lib/features/auth/data/user_repository.g.dart',
          "part of 'user_repository.dart';\n\nclass UserDto {}\n");
      write('lib/features/auth/auth.dart',
          "export 'data/user_repository.dart' show UserRepository;\n");
      write('lib/features/home/home_page.dart',
          "import '../auth/auth.dart';\n\nconst title = 'class User {}';\n");
      write('lib/core/user.dart', 'class User {}\n');
      write('lib/legacy/user.dart', 'typedef User = Object;\n');
    });

    test('gives the file, the line, the barrel and the import to paste', () {
      List<String> find([List<String> more = const []]) => [
            '--find',
            'UserRepository',
            '--from',
            'lib/features/home/home_page.dart',
            ...more,
          ];

      final result = run(find());

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
UserRepository  class  lib/features/auth/data/user_repository.dart:4
  package:demo/features/auth/data/user_repository.dart
  exported by lib/features/auth/auth.dart
  import for lib/features/home/home_page.dart:
    import '../auth/data/user_repository.dart';
''');
      // In the form --where --from gives, which a typed flag decides.
      expect(
          run(find(['--package-imports'])).stdout,
          contains("    import 'package:demo/features/auth/data/"
              "user_repository.dart';\n"));
    });

    test(
        'a part\'s name is its library\'s, and a barrel that shows another '
        'is none', () {
      final result = run(['--find', 'UserDto']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
UserDto  class  lib/features/auth/data/user_repository.g.dart:3
  part of lib/features/auth/data/user_repository.dart
  package:demo/features/auth/data/user_repository.dart
''');
    });

    test('a name declared twice gives both, and none in a comment or string',
        () {
      final result = run(['--find', 'User']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
User  class  lib/core/user.dart:1
  package:demo/core/user.dart

User  typedef  lib/legacy/user.dart:1
  package:demo/legacy/user.dart
''');
    });

    test('from the file that declares it, no import is needed', () {
      final result = run(['--find', 'User', '--from', 'lib/core/user.dart']);

      expect(result.stdout,
          contains('  lib/core/user.dart declares it: no import needed\n'));
    });

    test('a part that no library parts gives no import (#389)', () {
      write(
          'lib/orphan.dart', "part of 'core/user.dart';\n\nclass Orphan {}\n");

      final result = run(['--find', 'Orphan', '--from', 'lib/core/user.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, isNot(contains('import for')));
      expect(
          result.stdout,
          contains('  no import reaches it: lib/orphan.dart is a part that no '
              'library parts\n'));
    });

    test('from a part, the import is for its library', () {
      final result = run([
        '--find',
        'User',
        'UserRepository',
        '--from',
        'lib/features/auth/data/user_repository.g.dart',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stderr,
          'Warning: lib/features/auth/data/user_repository.g.dart is a part, '
          'which cannot hold imports: the import lines are for '
          'lib/features/auth/data/user_repository.dart, its library.\n');
      expect(
          result.stdout,
          contains('  import for lib/features/auth/data/user_repository.dart:\n'
              "    import '../../../core/user.dart';\n"));
      expect(
          result.stdout,
          contains('  lib/features/auth/data/user_repository.dart declares '
              'it: no import needed\n'));
    });

    test('answers in the --format=json envelope, a member\'s names too', () {
      final result = run([
        '--find',
        'Cart',
        'UserDto',
        '--from',
        'lib/core/user.dart',
        '--format=json',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'find');
      expect(json['changed'], isEmpty);
      expect(json['find'], [
        {
          'name': 'Cart',
          'kind': 'class',
          'path': 'packages/core/lib/src/cart.dart',
          'declaredIn': 'packages/core/lib/src/cart.dart',
          'line': 2,
          'uri': 'package:shop_core/src/cart.dart',
          'package': 'shop_core',
          'member': 'packages/core',
          'exportedBy': [],
          'directive': null,
          'source': 'project',
        },
        {
          'name': 'UserDto',
          'kind': 'class',
          'path': 'lib/features/auth/data/user_repository.dart',
          'declaredIn': 'lib/features/auth/data/user_repository.g.dart',
          'line': 3,
          'uri': 'package:demo/features/auth/data/user_repository.dart',
          'package': 'demo',
          'member': null,
          'exportedBy': [],
          'directive': "import '../features/auth/data/user_repository.dart';",
          'source': 'project',
        },
      ]);
    });

    group('from another package (#432)', () {
      String? importOf(String name, String from) {
        final result = run(['--find', name, '--from', from, '--format=json']);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        final json = jsonDecode(result.stdout as String) as Map;
        return ((json['find'] as List).single as Map)['directive'] as String?;
      }

      test('names a public library, down a chain of exports', () {
        write('packages/core/lib/src/all.dart', "export 'cart.dart';\n");
        write('packages/core/lib/a.dart', "export 'src/cart.dart';\n");
        write('packages/core/lib/ui/src/z.dart',
            "export '../../src/cart.dart';\n");
        expect(importOf('Cart', 'lib/core/user.dart'),
            "import 'package:shop_core/a.dart';");

        write('packages/core/lib/shop_core.dart', "export 'src/all.dart';\n");
        expect(importOf('Cart', 'lib/core/user.dart'),
            "import 'package:shop_core/shop_core.dart';");
      });

      test('names the declaring file inside the package, or outside src/', () {
        write('packages/core/lib/shop_core.dart',
            "export 'src/cart.dart';\nexport 'open.dart';\n");
        write('packages/core/lib/open.dart', 'class Open {}\n');

        expect(importOf('Cart', 'packages/core/lib/src/b.dart'),
            "import 'cart.dart';");
        expect(importOf('Cart', 'packages/core/test/cart_test.dart'),
            "import 'package:shop_core/src/cart.dart';");
        expect(importOf('Open', 'lib/core/user.dart'),
            "import 'package:shop_core/open.dart';");
      });

      test('gives no import when no public library lets the name through', () {
        write('packages/core/lib/shop_core.dart',
            "export 'src/cart.dart' hide Cart;\n");
        write('packages/core/lib/other.dart',
            "export 'src/cart.dart' show Other;\n");

        final result = run(['--find', 'Cart', '--from', 'lib/core/user.dart']);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, '''
Cart  class  packages/core/lib/src/cart.dart:2
  package:shop_core/src/cart.dart
  no import reaches it: no public library of shop_core exports Cart
''');
      });

      test('a library that declares the name itself does not pass it on', () {
        write('packages/core/lib/shop_core.dart',
            "export 'src/cart.dart';\n\nclass Cart {}\n");

        final json = jsonDecode(run([
          '--find',
          'Cart',
          '--from',
          'lib/core/user.dart',
          '--format=json',
        ]).stdout as String) as Map;

        expect((json['find'] as List).map((e) => (e as Map)['directive']),
            ["import 'package:shop_core/shop_core.dart';", null]);
      });
    });

    test('a name declared nowhere is one line, and exit 1', () {
      final result = run(['--find', 'User', 'Nowhere']);

      expect(result.exitCode, 1);
      expect(result.stdout, startsWith('User  class  lib/core/user.dart:1\n'));
      expect(
          result.stderr,
          'Error: no project file, dart: library or dependency declares '
          'Nowhere at its top level.\n');

      final private = run(['--find', '_User', '--format=json']);
      expect(private.exitCode, 1);
      final json = jsonDecode(private.stdout as String) as Map;
      expect(json['find'], isEmpty);
      expect(json['errors'],
          ['_User is private, and --find reads public names only.']);
    });

    for (final (args, error) in [
      (['--find'], 'Error: --find takes the names to look up'),
      (
        ['--find', 'User', '--from', 'lib/core'],
        'Error: --from takes a file, and lib/core is a folder.',
      ),
      (
        ['--find', 'User', '--from', '../elsewhere.dart'],
        'Error: --from takes a file inside the project',
      ),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, startsWith(error));
      });
    }
  });

  group('--find in dependencies (#313)', () {
    setUp(fakeDependencies);

    List<Map<String, Object?>> found(ProcessResult result) => [
          for (final entry
              in (jsonDecode(result.stdout as String) as Map)['find'] as List)
            entry as Map<String, Object?>,
        ];

    test('lists the project, then a dependency, then a transitive one', () {
      final text = run(['--find', 'Client', '--from', 'lib/a.dart']);

      expect(text.exitCode, 0, reason: '${text.stderr}');
      final out = text.stdout as String;
      expect(
          out,
          allOf(
            contains("Client  class  lib/client.dart:1\n"
                '  package:demo/client.dart\n'),
            contains('\nClient  class  package:http/http.dart\n'),
            contains('  also through package:http/browser.dart\n'),
            contains("  import for lib/a.dart:\n    import 'client.dart';\n"),
            contains("    import 'package:http/http.dart';\n"),
            contains(
                '\nClient  class  package:collection_x/collection_x.dart\n'),
            contains("    import 'package:collection_x/collection_x.dart';\n"),
          ));
      // In the order of the answers, and only the transitive one is marked.
      expect(out.indexOf('lib/client.dart'),
          lessThan(out.indexOf('package:http/http.dart')));
      expect(out.indexOf('package:http/http.dart'),
          lessThan(out.indexOf('package:collection_x/collection_x.dart')));
      expect('not in your pubspec'.allMatches(out), hasLength(1));
      expect(out.indexOf('not in your pubspec'),
          greaterThan(out.indexOf('package:collection_x')));

      final json = run(['--find', 'Client', '--format=json']);
      expect(found(json).map((e) => (e['source'], e['uri'], e['package'])), [
        ('project', 'package:demo/client.dart', 'demo'),
        ('dependency', 'package:http/http.dart', 'http'),
        (
          'transitive',
          'package:collection_x/collection_x.dart',
          'collection_x'
        ),
      ]);
      final http = found(json)[1];
      expect(http['exportedBy'], ['package:http/browser.dart']);
      expect(http['member'], isNull);
      expect(http['directive'], isNull);
      expect(http['declaredIn'], endsWith('.deps/http/lib/src/client.dart'));
      expect(http['line'], 1);
      // The public URI, never a file under src/.
      for (final entry in found(json)) {
        expect(entry['uri'], isNot(contains('/src/')));
      }
    });

    test('a name of dart:ui is given by the Flutter library that exports it',
        () {
      fakeFlutter();

      final json = run(['--find', 'Color', '--format=json']);

      expect(json.exitCode, 0, reason: '${json.stderr}');
      expect(found(json).map((e) => (e['source'], e['uri'], e['package'])), [
        ('dependency', 'package:flutter/painting.dart', 'flutter'),
      ]);
    });

    test('--from a workspace member marks what its own pubspec does not list',
        () {
      workspaceMember();

      final json = run([
        '--find',
        'Hidden',
        '--from',
        'packages/one/lib/b.dart',
        '--format=json',
      ]);

      expect(found(json).single['source'], 'transitive');
    });

    test('a library that shows another name does not reach this one', () {
      final result = run(['--find', 'Hidden', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      // http.dart shows Client only, so browser.dart is the one that reaches
      // Hidden, though the package's own library is the first choice.
      final entry = found(result).single;
      expect(entry['uri'], 'package:http/browser.dart');
      expect(entry['exportedBy'], isEmpty);
    });

    test('with no package_config.json, it says to run pub get and goes on', () {
      File('${temp.path}/.dart_tool/package_config.json').deleteSync();

      final result = run(['--find', 'Client', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(found(result).single['source'], 'project');
      final warnings = (jsonDecode(result.stdout as String) as Map)['warnings'];
      expect(warnings, hasLength(1));
      expect(warnings.single, contains('dart pub get'));
    });

    test('with a package_config.json that does not parse, the same', () {
      File('${temp.path}/.dart_tool/package_config.json')
          .writeAsStringSync('{ not json');

      final result = run(['--find', 'Client', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(found(result).single['source'], 'project');
      expect((jsonDecode(result.stdout as String) as Map)['warnings'].single,
          allOf(contains('could not be read'), contains('dart pub get')));
    });

    test('reads the SDK: a name in dart:async and dart:io, none in dart:core',
        () {
      final result =
          run(['--find', 'Completer', 'File', 'String', '--format=json']);

      expect(result.exitCode, 1);
      final document = jsonDecode(result.stdout as String) as Map;
      final entries = found(result);
      expect(entries.map((e) => (e['name'], e['uri'], e['source'])), [
        ('Completer', 'dart:async', 'sdk'),
        ('File', 'dart:io', 'sdk'),
      ]);
      expect(entries.first['package'], isNull);
      expect(document['errors'], [
        'no project file, dart: library or dependency declares String at its '
            'top level.',
      ]);
    });

    test('with no SDK to read, it says so and searches the rest', () {
      final result = Process.runSync(
        Platform.resolvedExecutable,
        [cli, '--find', 'Client', 'Completer', '--format=json'],
        workingDirectory: temp.path,
        environment: {'TIDY_IMPORTS_DART_SDK': '${temp.path}/.no_sdk'},
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );

      expect(result.exitCode, 1);
      final document = jsonDecode(result.stdout as String) as Map;
      expect(document['warnings'], [
        allOf(contains('lib/libraries.json'), contains('no dart: library')),
      ]);
      expect(found(result).map((e) => e['source']),
          ['project', 'dependency', 'transitive']);
    });

    test('a link in a package\'s lib/ is not followed (#313)', () {
      File('${temp.path}/.hidden/target.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('class Linked {}\n');
      Link('${temp.path}/.deps/http/lib/linked.dart')
          .createSync('${temp.path}/.hidden/target.dart');

      final result = run(['--find', 'Linked', '--format=json']);

      expect(result.exitCode, 1);
      expect(found(result), isEmpty);
    }, skip: Platform.isWindows ? 'links need a privilege on Windows' : null);

    test('an export that leaves the folders the config names is not read', () {
      File('${temp.path}/.hidden/outside.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('class Outside {}\n');
      File('${temp.path}/.deps/http/lib/escape.dart')
          .writeAsStringSync("export '../../../.hidden/outside.dart';\n");

      final result = run(['--find', 'Outside', '--format=json']);

      expect(result.exitCode, 1);
      expect(found(result), isEmpty);
    });
  });

  group('--place (#302)', () {
    void write(String path) =>
        File('${temp.path}/$path').createSync(recursive: true);

    // Repositories in each feature's data/, models in a member's features,
    // services in one folder, blocs split evenly, pages split unevenly. A fake
    // of each repository and a page object under the test folders, which are
    // no place for the real file: the counts below leave them out.
    setUp(() {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nworkspace:\n  - packages/core\n');
      File('${temp.path}/packages/core/pubspec.yaml')
        ..createSync(recursive: true)
        ..writeAsStringSync('name: shop_core\n');
      for (final feature in ['cart', 'order', 'user']) {
        write('lib/features/$feature/data/${feature}_repository.dart');
        write('test/fakes/fake_${feature}_repository.dart');
        write('lib/features/$feature/bloc/${feature}_bloc.dart');
        write('lib/blocs/${feature}_list_bloc.dart');
        write('lib/services/${feature}_service.dart');
        write('packages/core/lib/src/$feature/${feature}_model.dart');
      }
      write('lib/features/cart/cart_page.dart');
      write('lib/features/user/user_page.dart');
      write('lib/features/order/view/order_page.dart');
      write('integration_test/pages/login_page.dart');
    });

    test('gives the folder and the count, and the path in a feature', () {
      final folder =
          run(['--place', 'wish_repository.dart', '--feature-depth=2']);
      final path = run([
        '--place',
        'wish_repository.dart',
        '--feature-depth=2',
        '--feature',
        'lib/features/wish/',
      ]);
      final one = run(['--place', 'push_service.dart']);

      expect(folder.exitCode, 0, reason: '${folder.stderr}');
      expect(folder.stdout, '''
lib/features/*/data/
  3 of 3 *_repository.dart files are in lib/features/*/data/
''');
      expect(path.stdout, '''
lib/features/wish/data/wish_repository.dart
  3 of 3 *_repository.dart files are in lib/features/*/data/
''');
      // Files in one feature keep its folder, which is the whole answer.
      expect(one.exitCode, 0, reason: '${one.stderr}');
      expect(one.stdout, startsWith('lib/services/push_service.dart\n'));
    });

    test('answers in the --format=json envelope, in a workspace member', () {
      final result = run([
        '--place=wish_model.dart',
        '--feature=packages/core/lib/src/wish',
        '--format=json',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'place');
      expect(json['place'], {
        'name': 'wish_model.dart',
        'suffix': '_model',
        'files': 3,
        'folder': 'packages/core/lib/src/*/',
        'path': 'packages/core/lib/src/wish/wish_model.dart',
        'folders': [
          {'folder': 'packages/core/lib/src/*/', 'files': 3},
        ],
      });
    });

    test('a tie or a split suggests nothing, and exit 1', () {
      final tie = run(['--place', 'x_bloc.dart', '--feature-depth=2']);
      final split =
          run(['--place', 'x_page.dart', '--feature-depth=2', '--format=json']);

      expect(tie.exitCode, 1);
      expect(tie.stdout, isEmpty);
      expect(
          tie.stderr,
          'Error: no clear folder for *_bloc.dart: 3 in lib/blocs/, 3 in '
          'lib/features/*/bloc/. --place names one that holds 3 of them or '
          'more and two in every three.\n');
      expect(split.exitCode, 1);
      final json = jsonDecode(split.stdout as String) as Map;
      expect((json['place'] as Map)['folder'], isNull);
      expect((json['place'] as Map)['folders'], [
        {'folder': 'lib/features/*/', 'files': 2},
        {'folder': 'lib/features/order/view/', 'files': 1},
      ]);
    });

    test('says the --feature-depth that finds the pattern', () {
      final result = run(['--place', 'wish_repository.dart']);

      expect(result.exitCode, 1);
      expect(
          result.stderr,
          endsWith(' At --feature-depth=2, 3 of 3 are in '
              'lib/features/*/data/.\n'));
    });

    test('warns that --feature does not move a one-folder answer', () {
      final result =
          run(['--place', 'push_service.dart', '--feature', 'lib/cart']);

      expect(result.exitCode, 0);
      expect(result.stderr, contains('--feature does not change where'));
    });

    for (final (args, error) in [
      (
        ['--place', 'x_widget.dart'],
        'Error: no project file is named *_widget.dart',
      ),
      (['--place', 'main.dart'], 'Error: --place takes the name of a Dart'),
      (['--place', 'cart_repository'], 'Error: --place takes the name of'),
      (
        [
          '--place',
          'x_repository.dart',
          '--feature-depth=2',
          '--feature=lib/x'
        ],
        'Error: --feature takes a folder in lib/features/,',
      ),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, startsWith(error));
      });
    }
  });

  group('--format=json (#135)', () {
    // The whole of stdout is the document: jsonDecode fails on anything else.
    Map<String, Object?> document(ProcessResult result) =>
        jsonDecode(result.stdout as String) as Map<String, Object?>;

    const generated = '// GENERATED CODE - DO NOT MODIFY BY HAND\n$unsorted';

    test('a sort lists what it changed, left alone and skipped', () {
      final a = libFile('a.dart')..writeAsStringSync(unsorted);
      libFile('ok.dart').writeAsStringSync(sorted);
      libFile('model.g.dart').writeAsStringSync(generated);

      final result = run(['--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(a.readAsStringSync(), sorted);
      expect(document(result), {
        'schemaVersion': 1,
        'tool': 'tidy_imports',
        'version': tidy.packageVersion,
        'mode': 'sort',
        'ok': true,
        'changed': [
          {'path': 'lib/a.dart'},
        ],
        'unchanged': 1,
        'skipped': [
          {'path': 'lib/model.g.dart', 'reason': 'generated'},
        ],
        'warnings': [],
        'errors': [],
      });
    });

    test('--exit-if-changed is a check, with each diff under --diff', () {
      libFile('a.dart').writeAsStringSync(unsorted);
      libFile('ok.dart').writeAsStringSync(sorted);

      final result = run(['--exit-if-changed', '--diff', '--format=json']);

      expect(result.exitCode, 1, reason: 'the exit code is the same');
      expect(libFile('a.dart').readAsStringSync(), unsorted);
      final json = document(result);
      expect(json['mode'], 'check');
      expect(json['ok'], false);
      expect(json['changed'], [
        {'path': 'lib/a.dart', 'diff': contains('+// Dart imports:')},
      ]);
      expect(json['unchanged'], 1);
      expect(json['errors'], isEmpty,
          reason: 'an unsorted file is what a check finds, not an error');
      expect(result.stderr, contains('not sorted'),
          reason: 'stderr says what it always said');
    });

    test('--dry-run says what would change and writes nothing', () {
      libFile('a.dart').writeAsStringSync(unsorted);

      final result = run(['--dry-run', '--format=json']);

      expect(result.exitCode, 0);
      expect(libFile('a.dart').readAsStringSync(), unsorted);
      final json = document(result);
      expect(json['mode'], 'dry-run');
      expect(json['changed'], [
        {'path': 'lib/a.dart'},
      ]);
    });

    test('--move says where the file went and what points at it now', () {
      libFile('a.dart').writeAsStringSync('class A {}\n');
      libFile('b.dart').writeAsStringSync("import 'a.dart';\n");

      final result =
          run(['--move', 'lib/a.dart', 'lib/core/a.dart', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(libFile('core/a.dart').existsSync(), isTrue);
      final json = document(result);
      expect(json['mode'], 'move');
      expect(json['moved'], [
        {'from': 'lib/a.dart', 'to': 'lib/core/a.dart'},
      ]);
      expect(json['changed'], [
        {'path': 'lib/b.dart'},
      ]);
      expect(json.containsKey('unchanged'), isFalse);
    });

    test('--moves - reads stdin, and moved lists each file (#140)', () async {
      File('${temp.path}/lib/a/x.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('class X {}\n');
      File('${temp.path}/lib/a/notes.txt').writeAsStringSync('notes\n');
      libFile('b.dart').writeAsStringSync("import 'a/x.dart';\n");

      final process = await Process.start(
        Platform.resolvedExecutable,
        [cli, '--moves', '-', '--format=json'],
        workingDirectory: temp.path,
      );
      final stdout = process.stdout.transform(utf8.decoder).join();
      final stderr = process.stderr.transform(utf8.decoder).join();
      process.stdin.writeln('lib/a lib/c');
      await process.stdin.close();

      expect(await process.exitCode, 0, reason: await stderr);
      final json = jsonDecode(await stdout) as Map<String, Object?>;
      expect(json['mode'], 'move');
      expect(json['moved'], [
        {'from': 'lib/a/x.dart', 'to': 'lib/c/x.dart'},
        {'from': 'lib/a/notes.txt', 'to': 'lib/c/notes.txt'},
      ]);
      expect(json['changed'], [
        {'path': 'lib/b.dart'},
      ]);
    });

    test('--moves - says stdin that is not UTF-8 cannot be read (#284)',
        () async {
      final process = await Process.start(
        Platform.resolvedExecutable,
        [cli, '--moves', '-'],
        workingDirectory: temp.path,
      );
      final stderr = process.stderr.transform(utf8.decoder).join();
      final stdout = process.stdout.drain<void>();
      process.stdin.add([...utf8.encode('lib/a.dart '), 0xFF, 0xFE, 0x0A]);
      await process.stdin.close();

      expect(await process.exitCode, 1);
      await stdout;
      expect(await stderr, startsWith('Error: could not read stdin: '));
    });

    test('--doctor lists each mismatch, and --apply the file it wrote', () {
      File('${temp.path}/analysis_options.yaml')
          .writeAsStringSync('linter:\n  rules:\n    - directives_ordering\n');

      final result = run(['--doctor', '--exit-if-changed', '--format=json']);

      expect(result.exitCode, 1);
      final json = document(result);
      expect(json['mode'], 'doctor');
      expect(json['ok'], false);
      expect(json['mismatches'], [
        for (final key in ['flat', 'sort_exports'])
          {
            'key': key,
            'found': false,
            'want': true,
            'fixable': true,
            'kind': 'fight',
            'message': contains('directives_ordering'),
          },
      ]);
      expect(json['changed'], isEmpty);

      final applied = run(['--doctor', '--apply', '--format=json']);

      expect(applied.exitCode, 0, reason: '${applied.stderr}');
      expect(document(applied)['changed'], [
        {'path': 'pubspec.yaml'},
      ]);
    });

    test('a warning is in the document, and still on stderr', () {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\ntidy_imports:\n  flatt: true\n');
      libFile('a.dart').writeAsStringSync(sorted);

      final result = run(['--format=json']);

      expect(result.exitCode, 0);
      expect(document(result)['warnings'], [contains('`flatt`')]);
      expect(result.stderr, contains('Warning: unknown option `flatt`'));
    });

    test('an error is in the document, a refused command line too', () {
      libFile('a.dart').writeAsStringSync(unsorted);

      for (final args in [
        ['--format=json', '['],
        ['--format=json', '--diff'],
        ['--format=json', '--move', 'lib/a.dart'],
        // --report too, so the MCP tool import_report always answers JSON.
        ['--report', '--format=json', '--diff'],
        ['--report', '--format=json', '['],
      ]) {
        final result = run(args);

        expect(result.exitCode, 1, reason: '$args');
        final json = document(result);
        expect(json['ok'], false, reason: '$args');
        expect(json['errors'], hasLength(1), reason: '$args');
        expect(result.stderr, contains('Error: ${(json['errors'] as List)[0]}'),
            reason: '$args');
      }
      expect(libFile('a.dart').readAsStringSync(), unsorted);
    });

    test('--report adds its own keys to the document, byte for byte', () {
      libFile('main.dart')
          .writeAsStringSync("import 'a.dart';\n\nvoid main() {}\n");
      libFile('a.dart').writeAsStringSync('class A {}\n');

      final result = run(['--report', '--format=json']);

      expect(result.exitCode, 0);
      expect(result.stderr, isEmpty);
      expect(result.stdout, '''
{
  "schemaVersion": 1,
  "tool": "tidy_imports",
  "version": "${tidy.packageVersion}",
  "mode": "report",
  "ok": true,
  "changed": [],
  "package": "demo",
  "featureDepth": 1,
  "summary": {
    "files": 2,
    "cycles": 0,
    "unreachable": 0,
    "forbidden": 0,
    "devOnly": 0
  },
  "files": [
    {
      "path": "lib/a.dart",
      "library": true,
      "feature": "lib",
      "imports": [],
      "importedBy": 1,
      "reachable": true,
      "cycle": null
    },
    {
      "path": "lib/main.dart",
      "library": true,
      "feature": "lib",
      "imports": [
        "lib/a.dart"
      ],
      "importedBy": 0,
      "reachable": true,
      "cycle": null
    }
  ],
  "cycles": [],
  "cuts": [],
  "unreachable": [],
  "forbidden": [],
  "misplaced": [],
  "untested": [
    "lib/a.dart",
    "lib/main.dart"
  ],
  "metrics": {
    "mostImported": [
      {
        "path": "lib/a.dart",
        "count": 1
      }
    ],
    "mostImporting": [
      {
        "path": "lib/main.dart",
        "count": 1
      }
    ],
    "features": [
      {
        "name": "lib",
        "files": 2,
        "afferent": 0,
        "efferent": 0,
        "instability": null,
        "untested": 2
      }
    ],
    "coupling": []
  },
  "dependencies": {
    "unused": [],
    "devOnly": [],
    "testOnly": []
  },
  "warnings": [],
  "errors": []
}
''');
    });
  });

  group('--deps (#136)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // session and api_client import each other; login reaches session from
    // another folder; a test reaches it only through a helper.
    setUp(() {
      write(
          'lib/core/session.dart',
          "import 'package:shared_preferences/shared_preferences.dart';\n"
              "import 'api_client.dart';\n");
      write('lib/core/api_client.dart',
          "import 'dart:io';\nimport 'session.dart';\n");
      write('lib/features/auth/login.dart',
          "import '../../core/session.dart';\n");
      write(
          'lib/main.dart',
          "import 'features/auth/login.dart';\n"
              "import 'package:demo/core/session.dart';\n"
              'void main() {}\n');
      write('test/core/session_test.dart',
          "import 'package:demo/core/session.dart';\n");
      write('test/helpers/fakes.dart',
          "import 'package:demo/features/auth/login.dart';\n");
      write('test/auth/login_test.dart', "import '../helpers/fakes.dart';\n");
    });

    test('lists what a file imports, what imports it and its tests', () {
      final result = run(['--deps', 'lib/core/session.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
lib/core/session.dart
  imports (2)
    lib/core/api_client.dart    ↺ cycle
    package:shared_preferences
  imported by (4)
    lib/core/api_client.dart      ↺ cycle
    lib/features/auth/login.dart
    lib/main.dart
    test/core/session_test.dart
  tests that reach it (2)
    test/core/session_test.dart
    test/auth/login_test.dart    (3, via test/helpers/fakes.dart)
''');
    });

    test('--depth follows both directions further, all to the end', () {
      Map<String, Object?> deps(List<String> args) => (jsonDecode(
          run(['--deps', 'lib/features/auth/login.dart', ...args]).stdout
              as String) as Map)['deps'][0] as Map<String, Object?>;

      expect(deps(['--format=json'])['imports'], ['lib/core/session.dart']);
      // A package is one step past the file that imports it: login imports
      // none, session imports shared_preferences.
      expect(deps(['--format=json'])['packages'], isEmpty);
      expect(deps(['--format=json', '--depth=2'])['packages'],
          ['shared_preferences']);
      expect(deps(['--format=json', '--depth=all']), {
        'path': 'lib/features/auth/login.dart',
        'imports': ['lib/core/session.dart', 'lib/core/api_client.dart'],
        'packages': ['shared_preferences'],
        'importers': [
          'lib/main.dart',
          'test/helpers/fakes.dart',
          'test/auth/login_test.dart',
        ],
        'tests': ['test/auth/login_test.dart'],
        'distance': {
          'lib/core/session.dart': 1,
          'lib/core/api_client.dart': 2,
          'lib/main.dart': 1,
          'test/helpers/fakes.dart': 1,
          'test/auth/login_test.dart': 2,
        },
        'cycleFiles': null,
      });
      expect(deps(['--format=json', '--depth=2'])['importers'], [
        'lib/main.dart',
        'test/helpers/fakes.dart',
        'test/auth/login_test.dart'
      ]);
    });

    group('the nearest first (#402)', () {
      // b and z import a, z in its feature; c reaches it through both, and
      // far_test through c.
      setUp(() {
        write('lib/cart/a.dart', '');
        write('lib/cart/z.dart', "import 'a.dart';\n");
        write(
            'lib/auth/b.dart',
            "import 'package:http/http.dart';\n"
                "import '../cart/a.dart';\n");
        write(
            'lib/auth/c.dart', "import '../cart/z.dart';\nimport 'b.dart';\n");
        write('test/far_test.dart', "import 'package:demo/auth/c.dart';\n");
        write('test/near_test.dart', "import 'package:demo/cart/a.dart';\n");
      });

      test('then the same feature, then by path, with the distance', () {
        final result = run(['--deps', 'lib/cart/a.dart', '--depth=all']);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, '''
lib/cart/a.dart
  imports (0)
  imported by (5)
    lib/cart/z.dart
    lib/auth/b.dart
    test/near_test.dart
    lib/auth/c.dart      (2, via lib/auth/b.dart)
    test/far_test.dart   (3, via lib/auth/c.dart)
  tests that reach it (2)
    test/near_test.dart
    test/far_test.dart   (3, via lib/auth/c.dart)
''');
        final json = jsonDecode(run([
          '--deps',
          'lib/cart/a.dart',
          '--depth=all',
          '--format=json',
        ]).stdout as String) as Map;
        expect(((json['deps'] as List).single as Map)['distance'], {
          'lib/cart/z.dart': 1,
          'lib/auth/b.dart': 1,
          'test/near_test.dart': 1,
          'lib/auth/c.dart': 2,
          'test/far_test.dart': 3,
        });
      });

      test('--depth=1 keeps the neighbours by path', () {
        expect(run(['--deps', 'lib/cart/a.dart']).stdout, '''
lib/cart/a.dart
  imports (0)
  imported by (3)
    lib/auth/b.dart
    lib/cart/z.dart
    test/near_test.dart
  tests that reach it (2)
    test/near_test.dart
    test/far_test.dart   (3, via lib/auth/c.dart)
''');
      });

      test('a package past one step says so too', () {
        expect(run(['--deps', 'lib/auth/c.dart', '--depth=all']).stdout,
            startsWith('''
lib/auth/c.dart
  imports (4)
    lib/auth/b.dart
    lib/cart/z.dart
    lib/cart/a.dart  (2, via lib/auth/b.dart)
    package:http     (2, via lib/auth/b.dart)
'''));
      });

      test('a file of a cycle has the shorter of its two distances', () {
        write('lib/ring/x.dart', "import 'y.dart';\n");
        write('lib/ring/y.dart', "import 'w.dart';\n");
        write('lib/ring/w.dart', "import 'x.dart';\n");

        final result = run(['--deps', 'lib/ring/x.dart', '--depth=all']);
        expect(result.stdout, '''
lib/ring/x.dart
  imports (2)
    lib/ring/y.dart  ↺ cycle
    lib/ring/w.dart  ↺ cycle  (2, via lib/ring/y.dart)
  imported by (2)
    lib/ring/w.dart  ↺ cycle
    lib/ring/y.dart  ↺ cycle  (2, via lib/ring/w.dart)
  tests that reach it (0)
''');
        final json = jsonDecode(run([
          '--deps',
          'lib/ring/x.dart',
          '--depth=all',
          '--format=json',
        ]).stdout as String) as Map;
        expect(((json['deps'] as List).single as Map)['distance'],
            {'lib/ring/y.dart': 1, 'lib/ring/w.dart': 1});
      });
    });

    test('answers in the --format=json envelope, one entry per file', () {
      final result = run([
        '--deps',
        'lib/core/session.dart',
        'lib/main.dart',
        '--format=json',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'deps');
      expect(json['ok'], true);
      expect(json['changed'], isEmpty);
      expect(json.containsKey('unchanged'), isFalse);
      final [session, main] = json['deps'] as List;
      expect(session['cycleFiles'],
          ['lib/core/api_client.dart', 'lib/core/session.dart']);
      expect(main['path'], 'lib/main.dart');
      expect(main['importers'], isEmpty);
    });

    test("an example/ app's own package: imports resolve (#236)", () {
      write('example/pubspec.yaml', 'name: demo_example\n');
      write(
          'example/lib/main.dart',
          "import 'package:demo/main.dart';\n"
              "import 'package:demo_example/widgets.dart';\n");
      write('example/lib/widgets.dart', 'class Widgets {}\n');
      write('example/test/widgets_test.dart',
          "import 'package:demo_example/widgets.dart';\n");

      final json = jsonDecode(run([
        '--deps',
        'example/lib/main.dart',
        'example/lib/widgets.dart',
        '--format=json',
      ]).stdout as String) as Map;
      final [main, widgets] = json['deps'] as List;
      expect(main['imports'], ['example/lib/widgets.dart', 'lib/main.dart']);
      expect(main['packages'], isEmpty);
      expect(widgets['importers'],
          ['example/lib/main.dart', 'example/test/widgets_test.dart']);
      expect(widgets['tests'], ['example/test/widgets_test.dart']);

      expect(run(['--where', 'package:demo_example/widgets.dart']).stdout,
          'example/lib/widgets.dart  (demo_example, member example)\n');
      expect(run(['--where', 'example/lib/widgets.dart']).stdout,
          'package:demo_example/widgets.dart  (demo_example, member example)\n');
    });

    test('a path the graph does not know is one error, exit 1', () {
      final result = run(['--deps', 'lib/core/nope.dart']);

      expect(result.exitCode, 1);
      expect(result.stdout, isEmpty);
      expect(
          result.stderr,
          startsWith('Error: lib/core/nope.dart is not a Dart file in the '
              'import graph.'));
    });

    test('a package: URI names its file, as for --where (#266)', () {
      final result =
          run(['--deps', 'package:demo/core/session.dart', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect((json['deps'] as List).single['path'], 'lib/core/session.dart');
      expect(run(['--deps', 'package:demo/nope.dart']).stderr,
          contains('package:demo/nope.dart is not a Dart file in the import'));
    });

    for (final (args, error) in [
      (['--deps'], '--deps takes the Dart files to look at'),
      (['--deps', 'lib/main.dart', '--depth=0'], '--depth expects a whole'),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stderr, contains(error));
      });
    }
  });

  group('--why (#305)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // user reaches data in two steps through its mapper, and in three through
    // the barrel.
    setUp(() {
      write(
          'lib/domain/user.dart',
          "import 'dart:io';\n\n"
              "import 'package:demo/domain/domain.dart';\n"
              "import 'user_mapper.dart';\n");
      write('lib/domain/domain.dart', "export 'facade.dart';\n");
      write('lib/domain/facade.dart', "import '../data/api.dart';\n");
      write('lib/domain/user_mapper.dart',
          "import '../data/user_dto.dart'\n    show UserDto;\n");
      write('lib/data/api.dart', "part 'api.g.dart';\n");
      write('lib/data/api.g.dart', "part of 'api.dart';\n");
      write('lib/data/user_dto.dart', 'class UserDto {}\n');
    });

    test('prints the shortest chain to a folder, with each directive', () {
      final result = run(['--why', 'lib/domain/user.dart', 'lib/data/']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
lib/domain/user.dart
  → lib/domain/user_mapper.dart   line 4: import 'user_mapper.dart';
  → lib/data/user_dto.dart        line 1: import '../data/user_dto.dart' show UserDto;
''');
    });

    test('goes through exports and parts, and reads package: URIs', () {
      final result = run([
        '--why',
        'package:demo/domain/user.dart',
        'lib/data/api.g.dart',
        '--format=json',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'why');
      expect(json['ok'], true);
      expect(json['changed'], isEmpty);
      expect(json['why'], {
        'from': 'lib/domain/user.dart',
        'to': 'lib/data/api.g.dart',
        'chain': [
          {
            'from': 'lib/domain/user.dart',
            'line': 3,
            'directive': "import 'package:demo/domain/domain.dart';",
            'to': 'lib/domain/domain.dart',
          },
          {
            'from': 'lib/domain/domain.dart',
            'line': 1,
            'directive': "export 'facade.dart';",
            'to': 'lib/domain/facade.dart',
          },
          {
            'from': 'lib/domain/facade.dart',
            'line': 1,
            'directive': "import '../data/api.dart';",
            'to': 'lib/data/api.dart',
          },
          {
            'from': 'lib/data/api.dart',
            'line': 1,
            'directive': "part 'api.g.dart';",
            'to': 'lib/data/api.g.dart',
          },
        ],
      });
    });

    test('no chain is an answer, exit 0', () {
      final args = ['--why', 'lib/data/user_dto.dart', 'lib/domain'];
      final text = run(args);
      expect(text.exitCode, 0, reason: '${text.stderr}');
      expect(
          text.stdout,
          'No chain of imports leads from lib/data/user_dto.dart to '
          'lib/domain.\n');

      final json = jsonDecode(run([...args, '--format=json']).stdout as String);
      expect(json['ok'], true);
      expect(json['why']['chain'], isEmpty);
    });

    for (final (args, error) in [
      (['lib/domain/user.dart'], '--why takes two paths'),
      (['lib/nope.dart', 'lib/data'], 'lib/nope.dart is not a Dart file in'),
      (['lib/domain', 'lib/data'], 'lib/domain is not a Dart file in'),
      (['lib/domain/user.dart', 'lib/dat'], 'lib/dat is not a Dart file in'),
      (
        ['lib/domain/user.dart', 'lib/domain/user.dart'],
        '--why takes two different files'
      ),
      (['lib/domain/user.dart', 'lib/domain/'], 'is already in lib/domain/'),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(['--why', ...args]);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, startsWith('Error: '));
        expect(result.stderr, contains(error));
      });
    }
  });

  group('--uses (#309)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // User, behind a barrel of barrels, with files that only look like users.
    setUp(() {
      write('.dart_tool/package_config.json',
          '{"configVersion": 2, "packages": []}');
      write('lib/core/user.dart',
          "part 'user.g.dart';\n\nclass User {}\n\nclass Role {}\n");
      write('lib/core/user.g.dart',
          "part of 'user.dart';\n\nUser make() => User();\n");
      write('lib/core/models.dart', "export 'user.dart' show User;\n");
      write('lib/core/core.dart', "export 'models.dart';\n");
      write('lib/core/roles.dart', "export 'user.dart' hide User;\n");
      write('lib/login.dart',
          "import 'core/core.dart';\n\n// User\nfinal User? user = null;\n");
      write('lib/prefixed.dart',
          "import 'core/user.dart' as m;\n\nm.User? a;\nUser? b;\n");
      write(
          'lib/page.dart', "import 'core/user.dart';\n\npart 'page.g.dart';\n");
      write('lib/page.g.dart', "part of 'page.dart';\n\nUser? page;\n");
      write('lib/hidden.dart',
          "import 'core/user.dart' hide User;\n\nUser? a;\n");
      write(
          'lib/shown.dart', "import 'core/user.dart' show Role;\n\nUser? a;\n");
      write('lib/no_user.dart', "import 'core/roles.dart';\n\nUser? a;\n");
      write('lib/only_text.dart',
          "import 'core/user.dart';\n\nvar a = 'User'; class UserCard {}\n");
      write('test/login_test.dart', "import 'package:demo/login.dart';\n");
      write('test/role_test.dart',
          "import 'package:demo/core/roles.dart';\n\nRole? a;\n");
      write('test/user_test.dart',
          "import 'package:demo/core/user.dart';\n\nfinal a = User();\n");
    });

    test('lists the files that get the name and mention it', () {
      final result = run(['--uses', 'User']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
User  class  lib/core/user.dart:3
  files that mention it (6)
    lib/core/models.dart
      1: export 'user.dart' show User;
    lib/core/user.g.dart
      3: User make() => User();
    lib/login.dart
      4: final User? user = null;
    lib/page.g.dart
      3: User? page;
    lib/prefixed.dart
      3: m.User? a;
    test/user_test.dart
      3: final a = User();
  tests that reach them (3)
    test/login_test.dart
    test/role_test.dart
    test/user_test.dart
''');
    });

    test('--format=json, and a name no other file mentions is exit 0', () {
      final result = run(['--uses', 'make', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'uses');
      expect(json['ok'], true);
      expect(json['ambiguous'], false);
      expect(json['candidates'], isEmpty);
      expect(json['uses'], {
        'name': 'make',
        'kind': 'function',
        'path': 'lib/core/user.dart',
        'declaredIn': 'lib/core/user.g.dart',
        'line': 3,
        'files': isEmpty,
        'tests': isEmpty,
      });
    });

    test('warns that the uses of an extension by its members are missed', () {
      write('lib/core/string_x.dart',
          'extension StringX on String {\n  String get slug => this;\n}\n');
      write('lib/slug.dart',
          "import 'core/string_x.dart';\n\nfinal a = 'a'.slug;\n");

      final result = run(['--uses', 'StringX', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['uses']['files'], isEmpty);
      expect(json['warnings'], [
        'StringX is an extension: a file that only calls its members does not '
            'name it, so it is not listed. --deps lib/core/string_x.dart gives '
            'every importer.'
      ]);
      expect(
          jsonDecode(run(['--uses', 'User', '--format=json']).stdout as String)[
              'warnings'],
          isEmpty);
    });

    test('refuses a name several files declare, and <path>:<Name> picks', () {
      write('lib/features/cart/failure.dart', 'class Failure {}\n');
      write('lib/features/auth/failure.dart', '\nenum Failure { a }\n');
      write('lib/cart.dart',
          "import 'features/cart/failure.dart';\n\nFailure? a;\n");
      write('lib/auth.dart',
          "import 'features/auth/failure.dart';\n\nFailure? a;\n");
      // Its own Failure hides the one it imports.
      write('lib/own.dart',
          "import 'features/cart/failure.dart';\n\nclass Failure {}\n");

      final result = run(['--uses', 'Failure', '--format=json']);
      expect(result.exitCode, 1);
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['uses'], isNull);
      expect(json['ambiguous'], true);
      expect(json['candidates'], [
        {'path': 'lib/features/auth/failure.dart', 'line': 2, 'kind': 'enum'},
        {'path': 'lib/features/cart/failure.dart', 'line': 1, 'kind': 'class'},
        {'path': 'lib/own.dart', 'line': 3, 'kind': 'class'},
      ]);
      expect(json['errors'], [
        '3 project files declare Failure. Pick one: --uses '
            'lib/features/auth/failure.dart:Failure'
      ]);
      expect(
          result.stderr,
          contains(
              '  lib/features/cart/failure.dart:1  class  in lib/features\n'));

      for (final path in ['lib/', 'package:demo/']) {
        final picked = run([
          '--uses',
          '${path}features/cart/failure.dart:Failure',
          '--format=json',
        ]);
        expect(picked.exitCode, 0, reason: '${picked.stderr}');
        final uses = (jsonDecode(picked.stdout as String) as Map)['uses'];
        expect([for (final file in uses['files'] as List) file['path']],
            ['lib/cart.dart']);
      }
    });

    test('a getter and its setter in a part are one name', () {
      write('lib/level.dart', "part 'a.dart';\n\nint get level => 1;\n");
      write('lib/a.dart', "part of 'level.dart';\n\nset level(int v) {}\n");
      write('lib/up.dart', "import 'level.dart';\n\nvoid up() => level = 2;\n");

      for (final query in ['level', 'lib/level.dart:level']) {
        final result = run(['--uses', query, '--format=json']);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        final uses = (jsonDecode(result.stdout as String) as Map)['uses'];
        expect(uses['path'], 'lib/level.dart');
        expect([for (final file in uses['files'] as List) file['path']],
            ['lib/level.dart', 'lib/up.dart']);
      }
    });

    for (final (query, error) in [
      ('Nowhere', 'no project file declares Nowhere at its top level.'),
      ('Completer', 'it comes from dart:async, and --uses reads'),
      ('_User', '_User is private'),
      ('lib/core/user.dart:', '--uses takes a top-level name'),
      ('lib/nope.dart:User', 'lib/nope.dart is not a Dart file in'),
      ('lib/login.dart:User', 'lib/login.dart does not declare User'),
    ]) {
      test('refuses $query', () {
        final result = run(['--uses', query]);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, startsWith('Error: '));
        expect(result.stderr, contains(error));
      });
    }
  });

  group('--extract (#312, #403)', () {
    File at(String path, [String? content]) {
      final file = File('${temp.path}/$path');
      if (content != null) {
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
      }
      return file;
    }

    /// Every file of the project, to compare before and after.
    Map<String, String> snapshot() => {
          for (final entity in temp.listSync(recursive: true))
            if (entity is File)
              files.toPosix(entity.path): entity.readAsStringSync(),
        };

    const page = 'lib/cart/page.dart';
    setUp(() {
      at('.dart_tool/package_config.json',
          '{"configVersion": 2, "packages": []}');
      at(page, '''
// Dart imports:
import 'dart:async';
import 'dart:io';

// Project imports:
import '../core/json.dart';
import '../core/money.dart';

const kTax = 2;

/// An item.
@Deprecated('soon')
class Item {
  Item(this._count);

  final int _count;
  Timer? timer;

  Money get total => Money(_count);
}

/// The page.
class Page {
  final items = <Item>[];
  File? file;
  Json? json;
}
''');
      at('lib/core/money.dart',
          'class Money {\n  Money(this.v);\n\n  final int v;\n}\n');
      at('lib/core/json.dart', 'class Json {}\n');
    });

    test('moves the declaration with the imports it uses', () {
      final result = run(['--extract', 'Item', 'lib/cart/src/item.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stderr, isEmpty);
      expect(at('lib/cart/src/item.dart').readAsStringSync(), '''
// Dart imports:
import 'dart:async';

// Project imports:
import '../../core/money.dart';

/// An item.
@Deprecated('soon')
class Item {
  Item(this._count);

  final int _count;
  Timer? timer;

  Money get total => Money(_count);
}
''');
      expect(at(page).readAsStringSync(), '''
// Dart imports:
import 'dart:async';
import 'dart:io';

// Project imports:
import '../core/json.dart';
import '../core/money.dart';
import 'src/item.dart';

const kTax = 2;

/// The page.
class Page {
  final items = <Item>[];
  File? file;
  Json? json;
}
''');
      expect(result.stdout, contains('Created lib/cart/src/item.dart'));
      expect(result.stdout, contains('rewrote 1 file\n'));
    });

    test('fixes the files that use the name, and the barrels', () {
      String import(String line) => '// Project imports:\n$line\n';
      at('lib/all.dart', "export 'cart/page.dart';\n");
      at('lib/some.dart', "export 'cart/page.dart' show Page, Item;\n");
      at('lib/none.dart', "export 'cart/page.dart' hide Item;\n");
      at('lib/prefixed.dart',
          "import 'package:demo/cart/page.dart' as c;\n\nc.Item? a;\nc.Page? b;\n");
      at('lib/shown.dart', "import 'cart/page.dart' show Item;\n\nItem? a;\n");
      const other = "import 'cart/page.dart';\n\nPage? a; // Item\n";
      at('lib/other.dart', other);
      const own = "import 'cart/page.dart';\n\nclass Item {}\n\nPage? a;\n";
      at('lib/own.dart', own);
      // Its part uses the name, and only the library can import.
      at('lib/parted.dart',
          "import 'cart/page.dart';\n\npart 'parted_a.dart';\n");
      at('lib/parted_a.dart', "part of 'parted.dart';\n\nItem? a;\n");
      // Through a barrel, so nothing to change; it is not even sorted.
      const through = "import 'package:demo/all.dart';\nimport 'dart:io';\n\n"
          'Item? a;\n';
      at('test/through_test.dart', through);
      // CRLF and a byte order mark survive.
      at('test/direct_test.dart', '').writeAsBytesSync([
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode(
            "import 'package:demo/cart/page.dart';\r\n\r\nItem? a;\r\n"),
      ]);

      final result = run(['--extract', '$page:Item', 'lib/cart/item.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/all.dart').readAsStringSync(),
          "export 'cart/page.dart';\nexport 'cart/item.dart';\n");
      expect(at('lib/some.dart').readAsStringSync(),
          "export 'cart/page.dart' show Page;\nexport 'cart/item.dart' show Item;\n");
      expect(
          at('lib/none.dart').readAsStringSync(), "export 'cart/page.dart';\n");
      expect(
          at('lib/prefixed.dart').readAsStringSync(),
          '${import("import 'package:demo/cart/item.dart' as c;\n"
              "import 'package:demo/cart/page.dart' as c;")}'
          '\nc.Item? a;\nc.Page? b;\n');
      expect(at('lib/shown.dart').readAsStringSync(),
          '${import("import 'cart/item.dart' show Item;")}\nItem? a;\n');
      expect(at('lib/other.dart').readAsStringSync(), other);
      expect(at('lib/own.dart').readAsStringSync(), own);
      expect(at('lib/parted.dart').readAsStringSync(),
          contains("import 'cart/item.dart';\nimport 'cart/page.dart';\n"));
      expect(at('test/through_test.dart').readAsStringSync(), through);
      expect(at('test/direct_test.dart').readAsBytesSync(), [
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode('// Project imports:\r\n'
            "import 'package:demo/cart/item.dart';\r\n"
            "import 'package:demo/cart/page.dart';\r\n\r\nItem? a;\r\n"),
      ]);
    });

    test('imports the file it left when it uses what stayed, and warns', () {
      at('lib/tax.dart',
          'const kTax = 2;\n\nclass Item {\n  int tax = kTax;\n}\n\nItem? a;\n');

      final result = run(['--extract', 'lib/tax.dart:Item', 'lib/item.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/item.dart').readAsStringSync(),
          startsWith("// Project imports:\nimport 'tax.dart';\n\nclass Item"));
      expect(at('lib/tax.dart').readAsStringSync(),
          "// Project imports:\nimport 'item.dart';\n\nconst kTax = 2;\n\nItem? a;\n");
      expect(
          result.stderr,
          matches('^Warning: after the extraction, lib/.* would be an import '
              r'cycle\.\n$'));
    });

    test('an extension goes to every file that got it, with a warning', () {
      at('lib/x.dart',
          'extension IntX on int {\n  int get twice => this * 2;\n}\n');
      at('lib/a.dart', "import 'x.dart';\n\nfinal a = 1.twice;\n");

      final result = run(['--extract', 'IntX', 'lib/int_x.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/a.dart').readAsStringSync(), contains("'int_x.dart'"));
      expect(result.stderr, startsWith('Warning: IntX is an extension'));
    });

    test('--dry-run --diff writes nothing, and git applies what it shows', () {
      at('lib/shown.dart', "import 'cart/page.dart' show Item;\n\nItem? a;\n");
      final before = snapshot();
      const args = ['--extract', 'Item', 'lib/item.dart'];

      final dry = run([...args, '--dry-run', '--diff', '--format=json']);

      expect(dry.exitCode, 0, reason: '${dry.stderr}');
      expect(snapshot(), before);
      final json = jsonDecode(dry.stdout as String) as Map;
      expect(json['mode'], 'extract');
      expect(json['ok'], true);
      expect(json['ambiguous'], false);
      expect(json['extract'], {
        'name': 'Item',
        'kind': 'class',
        'from': page,
        'line': 13,
        'to': 'lib/item.dart',
      });
      final changed = json['changed'] as List;
      expect([for (final file in changed) file['path']],
          ['lib/item.dart', page, 'lib/shown.dart']);

      // What the run writes is what the diff says.
      expect(run(args).exitCode, 0);
      final after = snapshot();
      at('lib/item.dart').deleteSync();
      before.forEach((path, text) => File(path).writeAsStringSync(text));
      final patch = at('all.patch',
          [for (final file in changed) file['diff'] as String].join());
      // Git for Windows writes CRLF unless told not to.
      final applied = Process.runSync(
          'git', ['-c', 'core.autocrlf=false', 'apply', patch.path],
          workingDirectory: temp.path);
      expect(applied.exitCode, 0, reason: '${applied.stderr}');
      patch.deleteSync();
      expect(snapshot(), after);
    });

    test('refuses a name several files declare, and <path>:<Name> picks', () {
      at('lib/features/cart/failure.dart', 'class Failure {}\n');
      at('lib/features/auth/failure.dart', '\nenum Failure { a }\n');
      final before = snapshot();

      final result =
          run(['--extract', 'Failure', 'lib/x.dart', '--format=json']);

      expect(result.exitCode, 1);
      expect(snapshot(), before);
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['extract'], isNull);
      expect(json['changed'], isEmpty);
      expect(json['ambiguous'], true);
      expect(json['candidates'], [
        {'path': 'lib/features/auth/failure.dart', 'line': 2, 'kind': 'enum'},
        {'path': 'lib/features/cart/failure.dart', 'line': 1, 'kind': 'class'},
      ]);
      expect(json['errors'], [
        '2 project files declare Failure. Pick one: --extract '
            'lib/features/auth/failure.dart:Failure lib/x.dart'
      ]);
      expect(
          result.stderr,
          contains(
              '  lib/features/cart/failure.dart:1  class  in lib/features\n'));

      final picked = run([
        '--extract',
        'package:demo/features/cart/failure.dart:Failure',
        'lib/x.dart',
      ]);
      expect(picked.exitCode, 0, reason: '${picked.stderr}');
      expect(at('lib/x.dart').readAsStringSync(), 'class Failure {}\n');
      expect(at('lib/features/auth/failure.dart').readAsStringSync(),
          '\nenum Failure { a }\n');
    });

    for (final (args, error) in [
      (['Nope', 'lib/x.dart'], 'no project file declares Nope at its top'),
      (['Completer', 'lib/x.dart'], 'it comes from dart:async, and --extract'),
      (['_Item', 'lib/x.dart'], '_Item is private'),
      (['Item', page], '$page already exists'),
      (['Item', '../x.dart'], '../x.dart is outside it'),
      (['Item', 'lib/x'], 'does not end in .dart'),
      (['Item', 'lib/.x/x.dart'], 'a hidden folder'),
      (['Item', 'packages/one/lib/x.dart'], 'in package one'),
      (['Helped', 'lib/x.dart'], 'lib/helped.dart has the private name _help'),
      (['Parted', 'lib/x.dart'], 'lib/parted.dart has a part'),
      (['InPart', 'lib/x.dart'], 'lib/parted.dart has a part'),
      (['Made', 'lib/x.dart'], 'lib/made.dart is generated'),
      (
        ['Io', 'lib/x.dart'],
        'lib/io_user.dart:1 reaches lib/io.dart with a '
            'conditional directive'
      ),
      (['Money', 'test/x.dart'], 'test/x.dart is outside every lib/'),
    ]) {
      test('refuses ${args.join(' ')} and writes nothing', () {
        at('packages/one/pubspec.yaml', 'name: one\n');
        at('lib/helped.dart',
            'int _help() => 1;\n\nclass Helped {\n  int a = _help();\n}\n');
        at('lib/parted.dart', "part 'in.dart';\n\nclass Parted {}\n");
        at('lib/in.dart', "part of 'parted.dart';\n\nclass InPart {}\n");
        at('lib/made.dart',
            '// GENERATED CODE - DO NOT MODIFY BY HAND\n\nclass Made {}\n');
        at('lib/io.dart', 'class Io {}\n');
        at('lib/io_user.dart',
            "import 'web.dart' if (dart.library.io) 'io.dart';\n\nIo? a;\n");
        final before = snapshot();

        final result = run(['--extract', ...args]);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, startsWith('Error: '));
        expect(result.stderr, contains(error));
        expect(snapshot(), before);
      });
    }

    test('refuses a file it cannot write, and leaves the rest as it was', () {
      final locked = at(
          'lib/shown.dart', "import 'cart/page.dart' show Item;\n\nItem? a;\n");
      setReadOnly(locked, true);
      addTearDown(() => setReadOnly(locked, false));
      try {
        locked.openSync(mode: FileMode.append).closeSync();
        markTestSkipped('a read-only file does not stop this user');
        return;
      } on FileSystemException {
        // Read-only, as the test needs.
      }
      final before = snapshot();

      for (final dryRun in [
        ['--dry-run'],
        <String>[]
      ]) {
        final result =
            run(['--extract', 'Item', 'lib/new/item.dart', ...dryRun]);

        expect(result.exitCode, 1);
        expect(
            result.stderr, startsWith('Error: could not write lib/shown.dart'));
        expect(result.stderr, contains('nothing was written'));
        expect(snapshot(), before);
        expect(Directory('${temp.path}/lib/new').existsSync(), isFalse);
      }
    });

    test('refuses a new file under a file, in a dry run too', () {
      final before = snapshot();
      for (final dryRun in [
        ['--dry-run'],
        <String>[]
      ]) {
        final result = run(
            ['--extract', 'Item', 'lib/core/json.dart/item.dart', ...dryRun]);

        expect(result.exitCode, 1);
        expect(result.stderr, contains('could not write lib/core/json.dart/'));
        expect(result.stderr, contains('nothing was written'));
        expect(snapshot(), before);
      }
    });

    test('says once that a folder cannot be written, and writes nothing', () {
      final folder = Directory('${temp.path}/lib/locked')..createSync();
      Process.runSync('chmod', ['555', folder.path]);
      addTearDown(() => Process.runSync('chmod', ['755', folder.path]));
      final before = snapshot();

      final result = run(['--extract', 'Item', 'lib/locked/item.dart']);

      expect(result.exitCode, 1);
      expect(result.stderr, startsWith('Error: could not write lib/locked/'));
      expect('Error:'.allMatches('${result.stderr}'), hasLength(1));
      expect(snapshot(), before);
    },
        // Windows has no chmod, and root writes to a 555 folder anyway.
        skip: Platform.isWindows ||
            Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

    test('hides the name from the imports the file won over', () {
      // Its own declaration hid the package's and the other file's.
      Directory('${temp.path}/ui/lib/src').createSync(recursive: true);
      at('ui/lib/ui.dart', "export 'src/badge.dart';\n");
      at('ui/lib/src/badge.dart', 'class Badge {}\n\nclass Card {}\n');
      at(
          '.dart_tool/package_config.json',
          '{"configVersion": 2, "packages": '
              '[{"name": "ui", "rootUri": "../ui", "packageUri": "lib/"}]}');
      at('lib/other.dart', 'class Badge {}\n\nclass Other {}\n');
      // This one gives the file's own, which is no conflict.
      at('lib/all.dart', "export 'badges.dart';\n");
      at('lib/badges.dart', '''
import 'package:ui/ui.dart';

import 'all.dart';
import 'other.dart' hide Other;

class Badge {
  Card? card;
}

class Card {}

Badge? a;
''');

      final result =
          run(['--extract', 'lib/badges.dart:Badge', 'lib/badge.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/badges.dart').readAsStringSync(), '''
// Package imports:
import 'package:ui/ui.dart' hide Badge;

// Project imports:
import 'all.dart';
import 'badge.dart';
import 'other.dart' hide Other, Badge;

class Card {}

Badge? a;
''');
      final badge = at('lib/badge.dart').readAsStringSync();
      expect(badge, contains("import 'badges.dart';\n"));
      expect(badge, isNot(contains("ui.dart';")));
      final analyzed = Process.runSync(
          Platform.resolvedExecutable,
          [
            'analyze',
            '--suppress-analytics',
            'lib/badge.dart',
            'lib/badges.dart'
          ],
          workingDirectory: temp.path);
      // What only the declaration used stays behind, a warning.
      expect(analyzed.stdout,
          allOf(contains('issues found'), isNot(contains('error - '))),
          reason: '${analyzed.stderr}');
    });

    test('hides the name from an export of the file, used there or not', () {
      // Its own declaration won over the export, for whoever imports the file.
      at('lib/old.dart', 'class Tag {}\n\nclass Old {}\n');
      at('lib/tags.dart', "export 'old.dart';\n\nclass Tag {}\n");
      at('lib/tagged.dart', "import 'tags.dart';\n\nTag? a;\nOld? b;\n");

      final result = run(['--extract', 'lib/tags.dart:Tag', 'lib/tag.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at('lib/tags.dart').readAsStringSync(),
          "export 'old.dart' hide Tag;\n");
      expect(at('lib/tagged.dart').readAsStringSync(),
          contains("import 'tag.dart';\nimport 'tags.dart';\n"));
    });

    test('a quote or a dollar in a path is escaped in the imports', () {
      at(r"lib/it's/$page.dart",
          'class Sheet {}\n\nclass Leaf {\n  Sheet? sheet;\n}\n');

      final result = run(['--extract', 'Leaf', "lib/it's/leaf.dart"]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(at("lib/it's/leaf.dart").readAsStringSync(),
          contains("import '%24page.dart';\n"));
    });

    test('takes exactly a name and a file', () {
      final result = run(['--extract', 'Item']);

      expect(result.exitCode, 1);
      expect(result.stderr,
          startsWith('Error: --extract takes a name and the new file'));
    });
  });

  group('--context (#311, #401)', () {
    File write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    Map<String, Object?> context(List<String> args) {
      final result = run(['--context', ...args, '--format=json']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (jsonDecode(result.stdout as String) as Map)['context']
          as Map<String, Object?>;
    }

    /// Each file listed, with its reason.
    Map<Object?, Object?> reasons(Map<String, Object?> context) => {
          for (final file in context['files'] as List)
            file['path']: file['reason'],
        };

    test('lists the import tiers in order, and cuts what does not fit', () {
      write('lib/cart/cart.dart', "import '../core/money.dart';\n");
      write('lib/core/money.dart',
          "import 'big.dart';\nimport 'money.g.dart';\n");
      write('lib/core/money.g.dart',
          '// GENERATED CODE - DO NOT MODIFY BY HAND\n');
      write('lib/core/big.dart', '// ${'x' * 200}\n');
      write('lib/core/zero.dart', "import 'money.dart';\n");
      write('lib/app.dart', "import 'cart/cart.dart';\n");
      write('test/money_test.dart', "import 'package:demo/core/money.dart';\n");

      final result = run(['--context', 'lib/core/money.dart', '--budget=80']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, startsWith('''
lib/core/money.dart → 5 files, 75 of 80 bytes, 2 cut
  lib/core/big.dart     204  imports, cut: 80 bytes left
  lib/core/zero.dart     21  imported by
  lib/cart/cart.dart     29  imported by
  test/money_test.dart   39  test, cut: 30 bytes left
  lib/app.dart           25  imported by, 2 steps away
'''));

      final all = context(['package:demo/core/money.dart']);
      expect(all['budget'], isNull);
      expect((all['files'] as List).map((file) => file['cut']),
          everyElement(false));
      expect((all['files'] as List).last, {
        'path': 'lib/app.dart',
        'size': 25,
        'reason': 'imported by',
        'depth': 2,
        'together': null,
        'commits': null,
        'binary': false,
        'cut': false,
      });
    });

    test('refuses a file it does not know and a bad budget', () {
      libFile('a.dart').writeAsStringSync('');
      final unknown = run(['--context', 'lib/b.dart']);
      expect(unknown.exitCode, 1);
      expect(unknown.stderr,
          startsWith('Error: lib/b.dart is not a Dart file in the import'));
      for (final budget in ['0', 'x']) {
        final result = run(['--context', 'lib/a.dart', '--budget=$budget']);
        expect(result.exitCode, 1);
        expect(result.stderr, startsWith('Error: --budget expects a whole'));
      }
    });

    group('changed with it', () {
      final hasGit = () {
        try {
          return Process.runSync('git', ['--version']).exitCode == 0;
        } on ProcessException {
          return false;
        }
      }();
      final skip = hasGit ? false : 'git is not on PATH';

      void git(List<String> args, {String? at}) {
        final result = Process.runSync(
          'git',
          [
            '-c',
            'user.name=test',
            '-c',
            'user.email=test@example.com',
            '-c',
            'commit.gpgsign=false',
            ...args,
          ],
          workingDirectory: at ?? temp.path,
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }

      void commit() {
        git(['add', '-A']);
        git(['commit', '-q', '--no-verify', '-m', 'change']);
      }

      test('no repository: an empty tier, the line that says why, exit 0', () {
        libFile('a.dart').writeAsStringSync('');

        final result = run(['--context', 'lib/a.dart']);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stderr, isEmpty);
        final lines = (result.stdout as String).trim().split('\n');
        expect(lines, hasLength(2));
        expect(lines.last,
            startsWith('  changed with it: none, git gave no history: '));
      }, skip: skip);

      test('lists what the history shows, once, and what it skipped', () {
        git(['init', '-q']);
        // 4 commits count: the .arb is in 3, the file it imports in 3, the
        // golden, the deleted file and what tools write in 2, the README in 1.
        // apps/x is a package the graph does not read.
        write('apps/x/pubspec.yaml', 'name: x\n');
        write('lib/a.dart', "import 'b.dart';\n// 1\n");
        write('lib/b.dart', '// 1\n');
        write('lib/l10n/app_en.arb', '{}');
        write('README.md', 'demo\n');
        commit();
        write('lib/a.dart', "import 'b.dart';\n// 2\n");
        write('lib/b.dart', '// 2\n');
        write('lib/l10n/app_en.arb', '{"a": "a"}');
        File('${temp.path}/test/a.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync([137, 0, 1]);
        write('lib/gone.txt', '1');
        write('pubspec.lock', '# 1\n');
        write('windows/flutter/generated_plugins.cmake', '# 1\n');
        write('apps/x/lib/m.dart', '// 1\n');
        write('apps/x/lib/m.g.dart',
            '// GENERATED CODE - DO NOT MODIFY BY HAND\n// 1\n');
        commit();
        write('lib/a.dart', "import 'b.dart';\n// 3\n");
        write('lib/b.dart', '// 3\n');
        write('lib/l10n/app_en.arb', '{"a": "b"}');
        File('${temp.path}/test/a.png').writeAsBytesSync([137, 0, 2]);
        write('lib/gone.txt', '2');
        write('pubspec.lock', '# 2\n');
        write('windows/flutter/generated_plugins.cmake', '# 2\n');
        write('apps/x/lib/m.dart', '// 2\n');
        write('apps/x/lib/m.g.dart',
            '// GENERATED CODE - DO NOT MODIFY BY HAND\n// 2\n');
        commit();
        write('lib/a.dart', "import 'b.dart';\n// 4\n");
        File('${temp.path}/lib/gone.txt').deleteSync();
        git(['rm', '-q', '--cached', 'lib/gone.txt']);
        commit();
        // A format run of 60 files.
        write('lib/a.dart', "import 'b.dart';\n// 5\n");
        write('README.md', 'demo 2\n');
        for (var i = 0; i < 58; i++) {
          write('docs/$i.md', '$i\n');
        }
        commit();

        final found = context(['lib/a.dart', '--budget=6']);

        expect(reasons(found), {
          'lib/b.dart': 'imports',
          'lib/l10n/app_en.arb': 'changed with it',
          'apps/x/lib/m.dart': 'changed with it',
          'test/a.png': 'changed with it',
        });
        final [_, arb, _, png] = found['files'] as List;
        expect((arb['together'], arb['commits'], arb['cut']), (3, 4, true));
        expect((png['together'], png['binary'], png['cut']), (2, true, false));
        expect(found['used'], 5, reason: 'the binary file is not counted');
        expect(found['history'], {'commits': 4, 'skipped': 1, 'note': null});

        final text = run(['--context', 'lib/a.dart']).stdout;
        expect(text, contains('changed with it in 3 of 4 commits\n'));
        expect(text, contains('changed with it in 2 of 4 commits, binary\n'));
        expect(text, contains('skipped 1 commit of more than 50 files\n'));

        // The same history, cut where a CI checkout cuts it.
        final clone = Directory.systemTemp.createTempSync('tidy_imports_cli_');
        addTearDown(() => clone.deleteSync(recursive: true));
        git([
          'clone',
          '-q',
          '--depth=1',
          Uri.directory(temp.path).toString(),
          clone.path,
        ]);
        final shallow = Process.runSync(Platform.resolvedExecutable,
            ['run', cli, '--context', 'lib/a.dart'],
            workingDirectory: clone.path, stdoutEncoding: utf8);
        expect(shallow.exitCode, 0, reason: '${shallow.stderr}');
        expect(shallow.stdout, contains('imports'));
        expect(shallow.stdout,
            contains('changed with it: none, this is a shallow clone'));
        expect(shallow.stdout, isNot(contains('.arb')));
      }, skip: skip);

      test('a file in a folder that is a link now is not read', () {
        final outside =
            Directory.systemTemp.createTempSync('tidy_imports_cli_');
        addTearDown(() => outside.deleteSync(recursive: true));
        File('${outside.path}/x.txt').writeAsStringSync('outside');
        git(['init', '-q']);
        for (var i = 0; i < 2; i++) {
          write('lib/a.dart', '// $i\n');
          write('assets/x.txt', '$i');
          write('.github/ci.yml', '# $i\n');
          commit();
        }
        Directory('${temp.path}/assets').deleteSync(recursive: true);
        try {
          Link('${temp.path}/assets').createSync(outside.path);
        } on FileSystemException {
          markTestSkipped('this platform does not allow creating a link here');
          return;
        }

        expect(reasons(context(['lib/a.dart'])),
            {'.github/ci.yml': 'changed with it'});
      }, skip: skip);

      test('a move starts the history again, and the line says so', () {
        git(['init', '-q']);
        for (var i = 0; i < 2; i++) {
          write('lib/a.dart', '// $i\n');
          write('lib/a.arb', '$i');
          commit();
        }
        git(['mv', 'lib/a.dart', 'lib/b.dart']);
        expect(
            run(['--context', 'lib/b.dart']).stdout,
            contains(
                'none, no commit touches the file under this name (a move'));
        commit();
        expect(run(['--context', 'lib/b.dart']).stdout,
            contains('30% of the 1 that count under this name\n'));
      }, skip: skip);

      test('a project below the top of the repository, whatever git is set to',
          () {
        final app = Directory('${temp.path}/app')..createSync();
        git(['init', '-q']);
        git(['config', 'diff.relative', 'true']);
        git(['config', 'log.follow', 'true']);
        git(['config', 'log.showRoot', 'false']);
        write('app/pubspec.yaml', 'name: app\n');
        for (var i = 0; i < 2; i++) {
          write('app/lib/a.dart', '// $i\n');
          write('app/assets/ação.json', '$i');
          write('CHANGELOG.md', '$i');
          commit();
        }

        final result = Process.runSync(Platform.resolvedExecutable,
            ['run', cli, '--context', 'lib/a.dart', '--format=json'],
            workingDirectory: app.path, stdoutEncoding: utf8);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        final found = (jsonDecode(result.stdout as String) as Map)['context'];
        expect(reasons((found as Map).cast()),
            {'assets/ação.json': 'changed with it'});

        write('app/lib/new.dart', '');
        final fresh = Process.runSync(Platform.resolvedExecutable,
            ['run', cli, '--context', 'lib/new.dart'],
            workingDirectory: app.path, stdoutEncoding: utf8);
        expect(fresh.exitCode, 0, reason: '${fresh.stderr}');
        expect(
            fresh.stdout, contains('none, no commit touches the file under'));
      }, skip: skip);
    });
  });

  group('--affected (#141)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // login_test reaches session through a helper and login; main_test
    // reaches login through main; other_test reaches nothing.
    setUp(() {
      write('lib/core/session.dart', "import 'api_client.dart';\n");
      write('lib/core/api_client.dart', "import 'dart:io';\n");
      write('lib/features/auth/login.dart',
          "import '../../core/session.dart';\n");
      write('lib/main.dart',
          "import 'features/auth/login.dart';\nvoid main() {}\n");
      write('test/core/session_test.dart',
          "import 'package:demo/core/session.dart';\n");
      write('test/helpers/fakes.dart',
          "import 'package:demo/features/auth/login.dart';\n");
      write('test/auth/login_test.dart', "import '../helpers/fakes.dart';\n");
      write('test/main_test.dart', "import 'package:demo/main.dart';\n");
      write('test/other_test.dart', '');
    });

    List<Object?> affected(List<String> args) {
      final result = run(['--affected', ...args, '--format=json']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (jsonDecode(result.stdout as String) as Map)['affected'] as List;
    }

    test('names the tests that reach the changed files, and why', () {
      final result =
          run(['--affected', 'lib/core/session.dart', 'test/main_test.dart']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, '''
2 changed files → 3 of 4 tests
  test/main_test.dart          changed
  test/core/session_test.dart  imports lib/core/session.dart
  test/auth/login_test.dart    → test/helpers/fakes.dart → lib/features/auth/login.dart → lib/core/session.dart
''');
    });

    test('--format=paths prints one test per line, and nothing for none', () {
      final some =
          run(['--affected', 'lib/core/session.dart', '--format=paths']);
      expect(
          some.stdout,
          'test/core/session_test.dart\n'
          'test/auth/login_test.dart\n'
          'test/main_test.dart\n');

      write('lib/unused.dart', '');
      final none = run(['--affected', 'lib/unused.dart', '--format=paths']);
      expect(none.exitCode, 0, reason: '${none.stderr}');
      expect(none.stdout, isEmpty);
      // The text says it found none (#271).
      final text = run(['--affected', 'lib/unused.dart']);
      expect(text.exitCode, 0, reason: '${text.stderr}');
      expect(text.stdout, '1 changed file → 0 of 4 tests\n');
    });

    test('a package: URI names its file, as for --where (#266)', () {
      expect(affected(['package:demo/core/session.dart']),
          affected(['lib/core/session.dart']));
      final result = run(['--affected', 'package:demo/nope.dart']);
      expect(result.exitCode, 1);
      expect(result.stderr,
          contains('package:demo/nope.dart is not a file in the project.'));
    });

    test('answers in the --format=json envelope', () {
      final result =
          run(['--affected', 'lib/core/api_client.dart', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final json = jsonDecode(result.stdout as String) as Map;
      expect(json['mode'], 'affected');
      expect(json['ok'], true);
      expect(json['changed'], isEmpty);
      expect(json.containsKey('unchanged'), isFalse);
      expect(json['affected'], [
        {
          'path': 'test/core/session_test.dart',
          'because': 'lib/core/api_client.dart',
          'through': ['lib/core/session.dart'],
        },
        {
          'path': 'test/auth/login_test.dart',
          'because': 'lib/core/api_client.dart',
          'through': [
            'test/helpers/fakes.dart',
            'lib/features/auth/login.dart',
            'lib/core/session.dart',
          ],
        },
        {
          'path': 'test/main_test.dart',
          'because': 'lib/core/api_client.dart',
          'through': [
            'lib/main.dart',
            'lib/features/auth/login.dart',
            'lib/core/session.dart',
          ],
        },
      ]);
    });

    test('what imports cannot trace selects every test it may reach', () {
      // flutter test loads the config without an import.
      write('lib/theme.dart', '');
      write('test/flutter_test_config.dart',
          "import 'package:demo/theme.dart';\n");
      write('test/other_test.dart', "import 'package:demo/theme.dart';\n");
      write('test/helpers/unused.dart', '');
      write('packages/core/pubspec.yaml', 'name: core\n');
      write('packages/core/lib/core.dart', '');
      write('packages/core/test/core_test.dart',
          "import 'package:core/core.dart';\n");
      write('packages/core/assets/logo.svg', '');

      final viaConfig = {
        'because': 'test/flutter_test_config.dart',
        'through': null,
      };
      expect(affected(['lib/theme.dart']), [
        {
          'path': 'test/other_test.dart',
          'because': 'lib/theme.dart',
          'through': <String>[],
        },
        {'path': 'test/auth/login_test.dart', ...viaConfig},
        {'path': 'test/core/session_test.dart', ...viaConfig},
        {'path': 'test/main_test.dart', ...viaConfig},
      ]);
      expect(affected(['packages/core/assets/logo.svg']), [
        {
          'path': 'packages/core/test/core_test.dart',
          'because': 'packages/core/assets/logo.svg',
          'through': null,
        },
      ]);
      expect([
        for (final entry in affected(['test/helpers/unused.dart']))
          (entry as Map)['path'],
      ], [
        'test/auth/login_test.dart',
        'test/core/session_test.dart',
        'test/main_test.dart',
        'test/other_test.dart',
      ]);

      final result = run(['--affected', 'pubspec.yaml']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, startsWith('1 changed file → 5 of 5 tests\n'));
      expect(
          result.stdout,
          contains('  test/main_test.dart                '
              'pubspec.yaml is not Dart: every test of its package\n'));
    });

    test('a package under a test folder is data for the tests around it', () {
      // A fixture with a pubspec of its own: its scope held no test.
      write('packages/core/pubspec.yaml', 'name: core\n');
      write('packages/core/test/core_test.dart', '');
      write('packages/core/test/fixtures/fx/pubspec.yaml', 'name: fx\n');
      write('packages/core/test/fixtures/fx/data.json', '{}');
      write('packages/core/test/fixtures/fx/test/helper.dart', '');

      for (final file in ['data.json', 'pubspec.yaml', 'test/helper.dart']) {
        expect([
          for (final entry
              in affected(['packages/core/test/fixtures/fx/$file']))
            (entry as Map)['path'],
        ], [
          'packages/core/test/core_test.dart'
        ], reason: file);
      }
    });

    test("an example/ app's tests count, as --deps lists them (#259)", () {
      write('example/pubspec.yaml', 'name: demo_example\n');
      write('example/lib/widgets.dart', 'class Widgets {}\n');
      write('example/test/widgets_test.dart',
          "import 'package:demo_example/widgets.dart';\n");

      expect(affected(['example/lib/widgets.dart']), [
        {
          'path': 'example/test/widgets_test.dart',
          'because': 'example/lib/widgets.dart',
          'through': <String>[],
        },
      ]);
    });

    test('--format=paths names only the tests the root runs (#295)', () {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nworkspace:\n  - packages/core\n');
      // A workspace member, a package outside the workspace and an example/
      // app, each with a test that reaches session.
      for (final (dir, name) in [
        ('packages/core', 'core'),
        ('packages/other', 'other'),
        ('example', 'demo_example'),
      ]) {
        write('$dir/pubspec.yaml', 'name: $name\n');
        write('$dir/lib/$name.dart',
            "import 'package:demo/core/session.dart';\n");
        write('$dir/test/${name}_test.dart',
            "import 'package:$name/$name.dart';\n");
      }

      final result =
          run(['--affected', 'lib/core/session.dart', '--format=paths']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stdout,
          'test/core/session_test.dart\n'
          'packages/core/test/core_test.dart\n'
          'test/auth/login_test.dart\n'
          'test/main_test.dart\n');
      expect(
          result.stderr,
          'Warning: left out 2 affected tests of other packages, which dart '
          'test cannot run from here. Run them inside example, '
          'packages/other.\n');
      // The text and the JSON still name them, with the reason.
      expect(
          [
            for (final entry in affected(['lib/core/session.dart']))
              (entry as Map)['path'],
          ],
          containsAll([
            'example/test/demo_example_test.dart',
            'packages/other/test/other_test.dart'
          ]));
    });

    test('--format=paths leaves integration tests out (#320)', () {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\nworkspace:\n  - packages/core\n');
      write('packages/core/pubspec.yaml', 'name: core\n');
      for (final dir in ['', 'packages/core/']) {
        write('${dir}integration_test/app_test.dart',
            "import 'package:demo/core/session.dart';\n");
      }

      final result =
          run(['--affected', 'lib/core/session.dart', '--format=paths']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stdout,
          'test/core/session_test.dart\n'
          'test/auth/login_test.dart\n'
          'test/main_test.dart\n');
      expect(
          result.stderr,
          'Warning: left out 2 affected integration tests, which flutter test '
          'cannot run with unit tests. Run them with flutter test '
          'integration_test from the root, packages/core.\n');
      // The JSON still names them.
      expect(
          [
            for (final entry in affected(['lib/core/session.dart']))
              (entry as Map)['path'],
          ],
          containsAll([
            'integration_test/app_test.dart',
            'packages/core/integration_test/app_test.dart',
          ]));
    });

    test('warns about a file on disk that it did not read (#425)', () {
      write('other/nested/pubspec.yaml', 'name: nested\n');
      write('other/nested/lib/a.dart', '');

      final result =
          run(['--affected', 'other/nested/lib/a.dart', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stderr,
          contains('Warning: did not read other/nested/lib/a.dart,'));
      expect((jsonDecode(result.stdout as String) as Map)['warnings'],
          [contains('other/nested/lib/a.dart')]);

      // A big change does not print every path.
      final many = [
        for (final name in ['a', 'b', 'c', 'd']) 'other/nested/lib/$name.dart',
      ];
      for (final path in many) {
        write(path, '');
      }
      expect(run(['--affected', ...many]).stderr,
          contains('${many.take(3).join(', ')} (+1 more), so tests'));
    });

    for (final (args, error) in [
      (['--affected'], '--affected takes the changed files'),
      // Never handed to git, where it would be an option.
      (['--affected', '--since=--output=x'], 'starts with "-", which git'),
      (['--affected', '--since=main', 'lib/main.dart'], 'no file with it'),
      (['--affected', 'lib/nope.dart'], 'lib/nope.dart is not a file in'),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains(error));
      });
    }

    group('--since', () {
      final hasGit = () {
        try {
          return Process.runSync('git', ['--version']).exitCode == 0;
        } on ProcessException {
          return false;
        }
      }();
      final skip = hasGit ? false : 'git is not on PATH';

      void git(List<String> args) {
        final result = Process.runSync(
          'git',
          [
            '-c',
            'user.name=test',
            '-c',
            'user.email=test@example.com',
            '-c',
            'commit.gpgsign=false',
            ...args,
          ],
          workingDirectory: temp.path,
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }

      test('outside a git repository is one error, exit 1', () {
        final result = run(['--affected', '--since=main']);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        final lines = (result.stderr as String).trim().split('\n');
        expect(lines, hasLength(1));
        expect(lines.single,
            startsWith('Error: --since reads the changed files from git'));
      }, skip: skip);

      test('reads what changed since the ref: commits, edits, new files', () {
        write('.gitignore', '.dart_tool/\n');
        git(['init', '-q']);
        git(['add', '-A']);
        git(['commit', '-q', '--no-verify', '-m', 'base']);
        git(['branch', 'base']);
        // A committed rename, with the helper that imported it: main.dart
        // still names the old path, so git's rename must not hide it.
        File('${temp.path}/lib/features/auth/login.dart')
            .renameSync('${temp.path}/lib/features/auth/sign_in.dart');
        write('test/helpers/fakes.dart',
            "import 'package:demo/features/auth/sign_in.dart';\n");
        git(['add', '-A']);
        git(['commit', '-q', '--no-verify', '-m', 'rename']);
        // Not committed: a deleted file session.dart still imports, and a
        // test git does not track yet.
        File('${temp.path}/lib/core/api_client.dart').deleteSync();
        write('test/new_test.dart', '');

        expect(run(['--affected', '--since=base']).stderr, isEmpty);
        expect(affected(['--since=base']), [
          {
            'path': 'test/new_test.dart',
            'because': 'test/new_test.dart',
            'through': <String>[],
          },
          {
            'path': 'test/auth/login_test.dart',
            'because': 'test/helpers/fakes.dart',
            'through': <String>[],
          },
          {
            'path': 'test/core/session_test.dart',
            'because': 'lib/core/api_client.dart',
            'through': ['lib/core/session.dart'],
          },
          {
            'path': 'test/main_test.dart',
            'because': 'lib/features/auth/login.dart',
            'through': ['lib/main.dart'],
          },
        ]);
      }, skip: skip);
    });
  });

  group('--report --since (#298)', () {
    final hasGit = () {
      try {
        return Process.runSync('git', ['--version']).exitCode == 0;
      } on ProcessException {
        return false;
      }
    }();
    final skip = hasGit ? false : 'git is not on PATH';

    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    String git(List<String> args) {
      final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=test',
          '-c',
          'user.email=test@example.com',
          '-c',
          'commit.gpgsign=false',
          ...args,
        ],
        workingDirectory: temp.path,
        stdoutEncoding: utf8,
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return result.stdout as String;
    }

    Set<String> scratch() => {
          for (final entry in Directory.systemTemp.listSync())
            if (entry.path.contains('tidy_imports_since_')) entry.path,
        };

    // An app with two import cycles, one through generated code git ignores,
    // and a file nothing reaches: findings it has had all along.
    setUp(() {
      write('.gitignore', '.dart_tool/\n*.g.dart\n');
      write('tidy_imports.yaml',
          'forbidden_imports:\n  - from: /home/\n    to: /cart/\n');
      write('lib/main.dart',
          "import 'a.dart';\nimport 'router.dart';\nvoid main() {}\n");
      write('lib/a.dart', "import 'b.dart';\n");
      write('lib/b.dart', "import 'a.dart';\n");
      write('lib/router.dart', "import 'router.g.dart';\n");
      write('lib/router.g.dart', "import 'router.dart';\n");
      write('lib/old_dead.dart', '\n');
    });

    void commitBase() {
      git(['init', '-q']);
      git(['add', '-A']);
      git(['commit', '-q', '--no-verify', '-m', 'base']);
      git(['branch', 'base']);
    }

    test('a finding the ref already had is not new, and nothing is written',
        () {
      commitBase();
      final status = git(['status', '--porcelain']);
      final scratchBefore = scratch();

      final result = run(['--report', '--since=base', '--exit-if-changed']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stdout,
          '┏━━ What this change does to the import graph (since base)\n'
          '┗━━ ✔ 0 new findings\n');
      // Without --since the same project fails.
      expect(run(['--report', '--exit-if-changed']).exitCode, 1);
      // The repository, its index and its worktrees are as they were, and the
      // copy of the tree at the ref is gone.
      expect(git(['status', '--porcelain']), status);
      expect(git(['worktree', 'list']).trim().split('\n'), hasLength(1));
      expect(scratch(), scratchBefore);
    }, skip: skip);

    test('reports what the change added and what it fixed', () {
      commitBase();
      // Committed: a cycle between two features, which breaks the rule too.
      write('lib/cart/cart.dart', "import '../home/home.dart';\n");
      write('lib/home/home.dart', "import '../cart/cart.dart';\n");
      write(
          'lib/main.dart',
          "import 'a.dart';\nimport 'cart/cart.dart';\n"
              "import 'router.dart';\nimport 'user.dart';\nvoid main() {}\n");
      git(['add', '-A']);
      git(['commit', '-q', '--no-verify', '-m', 'cart']);
      // Not committed: a new file nothing reaches, and the old one deleted. A
      // new model with its generated part, which git ignores: the part was
      // not there at the ref, or it was fixed as a file nothing reaches.
      write('lib/new_dead.dart', '\n');
      File('${temp.path}/lib/old_dead.dart').deleteSync();
      write('lib/user.dart', "part 'user.g.dart';\n");
      write('lib/user.g.dart', "part of 'user.dart';\n");

      final json = run(['--report', '--since=base', '--format=json']);

      expect(json.exitCode, 0, reason: '${json.stderr}');
      final document = jsonDecode(json.stdout as String) as Map;
      // The keys of the report keep their meaning: the whole project.
      expect(document['cycles'], hasLength(3));
      final since = document['since'] as Map;
      expect(since['ref'], 'base');
      expect(since['commit'], matches(RegExp(r'^[0-9a-f]{40,64}$')));
      expect(since['new'], {
        'cycles': [
          ['lib/cart/cart.dart', 'lib/home/home.dart'],
        ],
        // At the index of the new cycle, not of the whole project's.
        'cuts': [
          {
            'from': 'lib/cart',
            'to': 'lib/home',
            'directives': [
              {'path': 'lib/cart/cart.dart', 'line': 1},
            ],
          },
        ],
        'forbidden': [
          {'from': 'lib/home/home.dart', 'to': 'lib/cart/cart.dart'},
        ],
        'unreachable': ['lib/new_dead.dart'],
        'misplaced': <Object>[],
        'dependencies': {
          'unused': <Object>[],
          'devOnly': <Object>[],
          'testOnly': <Object>[],
        },
        'coupling': [
          {'from': 'lib', 'to': 'lib/cart', 'edges': 1},
          {'from': 'lib/cart', 'to': 'lib/home', 'edges': 1},
          {'from': 'lib/home', 'to': 'lib/cart', 'edges': 1},
        ],
      });
      // The new features were not there at the ref (#314).
      expect(since['features'], [
        {
          'name': 'lib',
          'before': {'afferent': 0, 'efferent': 0, 'instability': null},
          'after': {'afferent': 0, 'efferent': 1, 'instability': 1},
        },
        {
          'name': 'lib/cart',
          'before': null,
          'after': {
            'afferent': 2,
            'efferent': 1,
            'instability': closeTo(1 / 3, 1e-9),
          },
        },
        {
          'name': 'lib/home',
          'before': null,
          'after': {'afferent': 1, 'efferent': 1, 'instability': 0.5},
        },
      ]);
      expect((since['fixed'] as Map)['unreachable'], ['lib/old_dead.dart']);
      expect((since['fixed'] as Map)['cycles'], isEmpty);
      expect(since['fixed'], isNot(contains('cuts')));

      final text = run(['--report', '--since=base', '--exit-if-changed']);

      expect(text.exitCode, 1);
      expect(
          text.stdout,
          '┏━━ What this change does to the import graph (since base)\n'
          '┃  ✖ 1 new import cycle:\n'
          '┃     lib/cart/cart.dart → lib/home/home.dart → lib/cart/cart.dart\n'
          '┃     cheapest cut: lib/cart → lib/home '
          '(1 import, against 1 the other way)\n'
          '┃       lib/cart/cart.dart:1\n'
          '┃  ✖ 1 new import that breaks a forbidden_imports rule:\n'
          '┃     lib/home/home.dart → lib/cart/cart.dart\n'
          '┃  ! 1 new file no entry point reaches:\n'
          '┃     lib/new_dead.dart\n'
          '┃  ! 3 new dependencies between features:\n'
          '┃     lib → lib/cart\n'
          '┃     lib/cart → lib/home\n'
          '┃     lib/home → lib/cart\n'
          '┃  ✔ Fixed: 1 file no entry point reaches\n'
          '┃     lib/old_dead.dart\n'
          '┃  3 features whose imports in or out changed:\n'
          '┃     lib: instability — → 1.00, out 0 → 1\n'
          '┃     lib/cart: instability — → 0.33, in 0 → 2, out 0 → 1\n'
          '┃     lib/home: instability — → 0.50, in 0 → 1, out 0 → 1\n'
          '┗━━ ✖ 3 new findings\n');
      expect(
          text.stderr,
          contains('3 new findings in the imports since base. Failing '
              'because --exit-if-changed was passed.'));

      // SARIF carries only what the change added, for code scanning.
      final sarif = run(['--report', '--since=base', '--format=sarif']);
      final results =
          (((jsonDecode(sarif.stdout as String) as Map)['runs'] as List).single
              as Map)['results'] as List;
      expect([for (final result in results) (result as Map)['ruleId']],
          ['import-cycle', 'unreachable-file', 'forbidden-import']);
      expect((((results.first as Map)['message']) as Map)['text'],
          endsWith('the other way): lib/cart/cart.dart:1.'));
    }, skip: skip);

    test('says how the coupling of a feature moved, and passes (#314)', () {
      write('lib/core/api.dart', '\n');
      write('lib/cart/cart.dart', "import '../core/api.dart';\n");
      write('lib/gone/gone.dart', "import '../core/api.dart';\n");
      write('lib/still/still.dart', "import '../core/api.dart';\n");
      write(
          'lib/main.dart',
          "import 'cart/cart.dart';\nimport 'gone/gone.dart';\n"
              "import 'still/still.dart';\nvoid main() {}\n");
      commitBase();
      File('${temp.path}/lib/gone/gone.dart').deleteSync();
      write('lib/cart/page.dart', "import '../core/api.dart';\n");
      write('lib/cart/cart.dart',
          "import '../core/api.dart';\nimport 'page.dart';\n");
      write(
          'lib/main.dart',
          "import 'cart/cart.dart';\nimport 'still/still.dart';\n"
              'void main() {}\n');

      final result = run(['--report', '--since=base', '--exit-if-changed']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      // Not lib/still, whose imports are as they were. lib/core's three
      // importers are other files, but still three.
      expect(
          result.stdout,
          '┏━━ What this change does to the import graph (since base)\n'
          '┃  ✔ Fixed: 2 dependencies between features\n'
          '┃     lib → lib/gone\n'
          '┃     lib/gone → lib/core\n'
          '┃  3 features whose imports in or out changed:\n'
          '┃     lib: out 3 → 2\n'
          '┃     lib/cart: instability 0.50 → 0.67, out 1 → 2\n'
          '┃     lib/gone: instability 0.50 → —, in 1 → 0, out 1 → 0\n'
          '┗━━ ✔ 0 new findings\n');
    }, skip: skip);

    test('a crafted tree writes nothing outside its folder', () async {
      commitBase();
      // What git takes on stdin, as `git` takes its arguments.
      Future<String> gitIn(List<String> args, String input) async {
        final process =
            await Process.start('git', args, workingDirectory: temp.path);
        final out = process.stdout.transform(utf8.decoder).join();
        final err = process.stderr.transform(utf8.decoder).join();
        process.stdin.write(input);
        await process.stdin.close();
        expect(await process.exitCode, 0, reason: await err);
        return (await out).trim();
      }

      // A commit no checkout would write, but git stores: a tree named `..`,
      // a link named like a Dart file, names with `\` and `:`, a hidden
      // folder. Each holds Dart that, written, is a file nothing reaches.
      final dart = await gitIn(
          ['hash-object', '-w', '--stdin'], "import 'main.dart';\n");
      final lib = await gitIn(
          ['mktree'],
          [
            git(['ls-tree', 'HEAD:lib']).trim(),
            '120000 blob $dart\tlink.dart',
            '100644 blob $dart\ta\\b.dart',
            '100644 blob $dart\ta:b.dart',
            '',
          ].join('\n'));
      final up = await gitIn(
          ['mktree'], '100644 blob $dart\ttidy_imports_298_escape.dart\n');
      final root = await gitIn(
          ['mktree'],
          [
            for (final line in git(['ls-tree', 'HEAD']).trim().split('\n'))
              if (!line.endsWith('\tlib')) line,
            '040000 tree $lib\tlib',
            '040000 tree $up\t..',
            '040000 tree $up\t.hidden',
            '',
          ].join('\n'));
      final crafted =
          git(['commit-tree', root, '-p', 'HEAD', '-m', 'crafted']).trim();
      // The commit HEAD and the ref share is the crafted one.
      git(['reset', '-q', '--soft', crafted]);
      final escape =
          File('${Directory.systemTemp.path}/tidy_imports_298_escape.dart');
      addTearDown(() {
        if (escape.existsSync()) escape.deleteSync();
      });
      final scratchBefore = scratch();

      final result = run(['--report', '--since=$crafted', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final since =
          (jsonDecode(result.stdout as String) as Map)['since'] as Map;
      const none = {
        'cycles': <Object>[],
        'forbidden': <Object>[],
        'unreachable': <Object>[],
        'misplaced': <Object>[],
        'dependencies': {
          'unused': <Object>[],
          'devOnly': <Object>[],
          'testOnly': <Object>[],
        },
        'coupling': <Object>[],
      };
      // None of them was read as a file at the ref.
      expect(since['new'], {...none, 'cuts': <Object>[]});
      expect(since['fixed'], none);
      expect(escape.existsSync(), isFalse);
      expect(scratch(), scratchBefore);
    }, skip: skip);

    test('a ref git does not have is one error, exit 1', () {
      commitBase();

      final result = run(['--report', '--since=nope']);

      expect(result.exitCode, 1);
      expect(result.stdout, isEmpty);
      final lines = (result.stderr as String).trim().split('\n');
      expect(lines, hasLength(1));
      expect(
          lines.single,
          startsWith('Error: --since reads the project at nope from git, and '
              '`git merge-base nope HEAD` failed'));
      expect(lines.single, endsWith('a CI checkout needs fetch-depth: 0.'));
    }, skip: skip);

    test('outside a git repository is one error, exit 1', () {
      final result = run(['--report', '--since=main', '--format=json']);

      expect(result.exitCode, 1);
      expect((result.stderr as String).trim().split('\n'), hasLength(1));
      final document = jsonDecode(result.stdout as String) as Map;
      expect(document['ok'], false);
      expect(document['errors'],
          [startsWith('--since reads the project at main from git')]);
    }, skip: skip);

    for (final (args, error) in [
      // Never handed to git, where it would be an option.
      (['--report', '--since=--output=x'], 'starts with "-", which git'),
      (
        ['--report', '--since=main', '--format=mermaid'],
        'so it takes --format=text, json or sarif, not --format=mermaid.'
      ),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains(error));
        expect(File('${temp.path}/x').existsSync(), isFalse);
      });
    }
  });

  group('--map (#138)', () {
    void write(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    // Two features on core, a cycle in core, a domain file that breaks the
    // rule and is dead with the data file it imports, a test and a script.
    setUp(() {
      write('tidy_imports.yaml', '''
feature_depth: 2
forbidden_imports:
  - from: /domain/
    to: /data/
''');
      write(
          'lib/main.dart',
          "import 'features/auth/login.dart';\n"
              "import 'features/cart/cart.dart';\n"
              'void main() {}\n');
      write('lib/core/api.dart', "import 'session.dart';\n");
      write('lib/core/session.dart', "import 'api.dart';\n");
      write('lib/features/auth/login.dart', "import '../../core/api.dart';\n");
      write(
          'lib/features/cart/cart.dart',
          "import '../../core/api.dart';\n"
              "import '../auth/login.dart';\n");
      write('lib/domain/user.dart', "import '../data/repo.dart';\n");
      write('lib/data/repo.dart', '\n');
      write('test/api_test.dart',
          "import 'package:demo/core/api.dart';\nvoid main() {}\n");
      write('tool/build.dart', 'void main() {}\n');
    });

    const map = '''
<!-- tidy_imports:map -->
## Project map (tidy_imports)

Packages: `demo` at `.`
Entry points: `lib/main.dart`

| Feature | Files | Imports | Instability |
|---|---|---|---|
| lib | 1 | lib/features/auth, lib/features/cart | 1.00 |
| lib/core | 2 | — | 0.00 |
| lib/data | 1 | — | 0.00 |
| lib/domain | 1 | lib/data | 1.00 |
| lib/features/auth | 1 | lib/core | 0.33 |
| lib/features/cart | 1 | lib/core, lib/features/auth | 0.67 |

Start here (the most imported): `lib/core/api.dart` (4), `lib/features/auth/login.dart` (2), `lib/core/session.dart` (1), `lib/data/repo.dart` (1), `lib/features/cart/cart.dart` (1)

Rules (forbidden_imports, regular expressions on the path):
- files matching `/domain/` may not import files matching `/data/`

Health: 1 cycle · 2 dead files · 1 forbidden import · 5 files no test reaches. Run `dart run tidy_imports --report` for the details.
<!-- /tidy_imports:map -->
''';

    test('prints the outline of the project', () {
      final result = run(['--map']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, map);
    });

    test('--feature-depth overrides the config, as for --report', () {
      final result = run(['--map', '--feature-depth=1']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('| lib/features | 2 | lib/core |'));
      expect(result.stdout, isNot(contains('| lib/features/auth |')));
    });

    test('--write appends the block, then replaces only the block', () {
      final agents = File('${temp.path}/AGENTS.md')
        ..writeAsStringSync('# Agents\n\nRead this first.');

      expect(run(['--map', '--write', 'AGENTS.md']).exitCode, 0);
      expect(agents.readAsStringSync(), '# Agents\n\nRead this first.\n\n$map');

      agents.writeAsStringSync(
          '${agents.readAsStringSync().replaceFirst('(4)', '(9)')}After.\n');
      expect(run(['--map', '--write', 'AGENTS.md']).exitCode, 0);
      expect(agents.readAsStringSync(),
          '# Agents\n\nRead this first.\n\n${map}After.\n');
    });

    test('--write - prints the map, and makes no file named - (#277)', () {
      final result = run(['--map', '--write', '-']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, map);
      expect(File('${temp.path}/-').existsSync(), isFalse);
    });

    test('the JSON names the --write file from the project root (#275)', () {
      final result = run(['--map', '--write', './AGENTS.md', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect((jsonDecode(result.stdout as String) as Map)['changed'], [
        {'path': 'AGENTS.md'}
      ]);
    });

    test('--write creates the file, and keeps a CRLF file in CRLF', () {
      Directory('${temp.path}/docs').createSync();
      expect(run(['--map', '--write', 'docs/map.md']).exitCode, 0);
      expect(File('${temp.path}/docs/map.md').readAsStringSync(), map);

      final crlf = File('${temp.path}/CLAUDE.md')
        ..writeAsStringSync('# Notes\r\n');
      expect(run(['--map', '--write', 'CLAUDE.md']).exitCode, 0);
      expect(crlf.readAsStringSync(),
          '# Notes\r\n\r\n${map.replaceAll('\n', '\r\n')}');
      final check = run(['--map', '--write', 'CLAUDE.md', '--exit-if-changed']);
      expect(check.exitCode, 0, reason: '${check.stderr}');
    });

    test('names the main public names of each feature, and its note (#301)',
        () {
      write('tidy_imports.yaml', '''
feature_depth: 2
feature_notes:
  lib/features/cart/: Shopping cart and checkout.
''');
      write(
          'lib/features/auth/login.dart',
          "import '../../core/api.dart';\n"
              'class LoginPage {}\n'
              'class _Hidden {}\n'
              'int counter = 0;\n');
      // Nothing imports it: its names come after LoginPage, and the sixth is
      // left out with a note that says where it is (#404).
      write('lib/features/auth/widgets.dart',
          'class E {}\nclass D {}\nclass C {}\nclass B {}\nclass A {}\n');
      write(
          'lib/features/cart/cart.dart',
          "import '../../core/api.dart';\n"
              "import '../auth/login.dart';\n"
              '/// class NotThis {}\n'
              'class CartPage {}\n'
              'enum CartState { empty }\n');
      write(
          'lib/core/api.dart',
          "import 'session.dart';\n"
              'class ApiClient {}\n'
              'typedef Json = Map<String, Object?>;\n'
              // Five names in core: all of them, and no note.
              'class Token {}\n');
      write(
          'lib/core/session.dart',
          "import 'api.dart';\n"
              "part 'session.g.dart';\n"
              "part 'session.freezed.dart';\n"
              'class Session {}\n');
      write(
          'lib/core/session.g.dart',
          "part of 'session.dart';\n"
              'mixin SessionCodec {}\n'
              'class \$SessionCopyWith {}\n');
      // A generator's public names are its plumbing, not the feature's (#392).
      write(
          'lib/core/session.freezed.dart',
          '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
              "part of 'session.dart';\n"
              'extension SessionPatterns on Session {}\n');
      // Outside every lib/, so their names are not even read (#303), and the
      // map is the one it was.
      write(
          'test/cart_test.dart',
          "import 'package:demo/features/cart/cart.dart';\n"
              'class CartFake {}\n'
              'void main() {}\n');
      write('tool/seed.dart', 'class Seeder {}\n');

      final result = run(['--map']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stdout,
          contains('|\n'
              '\n'
              '- **lib/core**\n'
              '  `ApiClient`, `Json`, `Token`, `Session`, `SessionCodec`\n'
              '- **lib/features/auth**\n'
              '  `LoginPage`, `A`, `B`, `C`, `D` (+1 more in '
              'lib/features/auth/)\n'
              '- **lib/features/cart**: Shopping cart and checkout.\n'
              '  `CartPage`, `CartState`\n'
              '\n'
              'Start here'));

      final json =
          jsonDecode(run(['--map', '--format=json']).stdout as String) as Map;
      expect(json['map'], contains('- **lib/features/cart**: Shopping cart'));
      expect((json['features'] as List).first,
          {'name': 'lib', 'files': 1, 'names': [], 'note': null});
      expect(
          (json['features'] as List).firstWhere(
              (feature) => feature['name'] == 'lib/features/auth')['names'],
          ['LoginPage', 'A', 'B', 'C', 'D']);
      expect((json['features'] as List).last, {
        'name': 'lib/features/cart',
        'files': 1,
        'names': ['CartPage', 'CartState'],
        'note': 'Shopping cart and checkout.',
      });
    });

    test('Start here says how many files it left out, and where (#404)', () {
      // The setUp's five imported files, and [files] more imported once.
      String startHere(int files) {
        write('lib/extra/hub.dart',
            [for (var i = 0; i < files; i++) "import 'a$i.dart';\n"].join());
        for (var i = 0; i < files; i++) {
          write('lib/extra/a$i.dart', '\n');
        }
        return (run(['--map']).stdout as String)
            .split('\n')
            .singleWhere((line) => line.startsWith('Start here'));
      }

      expect(startHere(5), endsWith('`lib/features/cart/cart.dart` (1)'));
      expect(
          startHere(6),
          endsWith('`lib/extra/a5.dart` (1) (+1 more — '
              '`--report --format=json` lists them all)'));
    });

    test('a note for a feature the map does not show is a warning (#301)', () {
      write('tidy_imports.yaml', '''
feature_depth: 2
forbidden_imports:
  - from: /domain/
    to: /data/
feature_notes:
  lib/features/gone: Gone.
''');
      const warning = 'option `feature_notes` has a note for '
          '`lib/features/gone`, which is no feature the map shows at '
          'feature_depth 2. Ignoring it.';

      final warned = run(['--map']);
      expect(warned.exitCode, 0, reason: '${warned.stderr}');
      expect(warned.stderr, 'Warning: $warning\n');
      expect(warned.stdout, map);

      final strict = run(['--map', '--strict-config', '--format=json']);
      expect(strict.exitCode, 1);
      expect((jsonDecode(strict.stdout as String) as Map)['errors'], [warning]);
      expect(strict.stderr, contains('Refusing to run under --strict-config'));
    });

    test('--exit-if-changed fails on a stale block and writes nothing', () {
      final agents = File('${temp.path}/AGENTS.md')..writeAsStringSync(map);
      final fresh = run(['--map', '--write', 'AGENTS.md', '--exit-if-changed']);
      expect(fresh.exitCode, 0, reason: '${fresh.stderr}');

      write('lib/core/theme.dart', '\n');
      final stale = run([
        '--map',
        '--write',
        'AGENTS.md',
        '--exit-if-changed',
        '--format=json',
      ]);

      expect(stale.exitCode, 1);
      expect(agents.readAsStringSync(), map);
      final json = jsonDecode(stale.stdout as String) as Map;
      expect(json['mode'], 'map');
      expect(json['ok'], false);
      expect(json['changed'], [
        {'path': 'AGENTS.md'}
      ]);
      expect(json['map'], contains('| lib/core | 3 | — | 0.00 |'));
      expect(json.containsKey('unchanged'), isFalse);
      // A finding, as an unsorted file is, not an error (#276).
      expect(json['errors'], isEmpty);
      expect(stale.stderr, contains('the map in AGENTS.md is out of date'));
    });

    test('a file with one marker and not the other is left alone', () {
      final agents = File('${temp.path}/AGENTS.md')
        ..writeAsStringSync('<!-- tidy_imports:map -->\nmine\n');

      final result = run(['--map', '--write', 'AGENTS.md']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('Fix it by hand; nothing was written.'));
      expect(agents.readAsStringSync(), '<!-- tidy_imports:map -->\nmine\n');
    });

    test('a marker quoted in the text is not the block', () {
      const prose = 'The map sits between `<!-- tidy_imports:map -->` and '
          '`<!-- /tidy_imports:map -->`.\n';
      final agents = File('${temp.path}/AGENTS.md')..writeAsStringSync(prose);

      expect(run(['--map', '--write', 'AGENTS.md']).exitCode, 0);
      expect(agents.readAsStringSync(), '$prose\n$map');
    });

    test('--write takes a file in the project, never through a link', () {
      final outside = Directory.systemTemp.createTempSync('tidy_imports_link_');
      addTearDown(() => outside.deleteSync(recursive: true));
      final sibling = outside.path.split(Platform.pathSeparator).last;

      final above = run(['--map', '--write', '../$sibling/map.md']);
      expect(above.exitCode, 1);
      expect(above.stderr, contains('writes a file in the project'));
      expect(File('${outside.path}/map.md').existsSync(), isFalse);

      final target = File('${outside.path}/target.md')
        ..writeAsStringSync('hello\n');
      try {
        Link('${temp.path}/AGENTS.md').createSync(target.path);
        Link('${temp.path}/docs').createSync(outside.path);
      } on FileSystemException {
        markTestSkipped('this platform does not allow creating a link here');
        return;
      }
      for (final path in ['AGENTS.md', 'docs/map.md']) {
        final result = run(['--map', '--write', path]);
        expect(result.exitCode, 1, reason: path);
        expect(result.stderr, contains('not through a link'), reason: path);
      }
      expect(target.readAsStringSync(), 'hello\n');
      expect(File('${outside.path}/map.md').existsSync(), isFalse);
    });

    test('names the packages --where names, an example/ app too (#259)', () {
      write('example/pubspec.yaml', 'name: demo_example\n');
      write('example/lib/main.dart', 'void main() {}\n');

      final result = run(['--map']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stdout,
          contains('Packages: `demo` at `.`, `demo_example` at `example`\n'
              'Entry points: `example/lib/main.dart`, `lib/main.dart`\n'));
      // The counts are still those of --report.
      expect(result.stdout, contains('Health: 1 cycle · 2 dead files · '));
    });

    test('leaves out a package under a test folder, a fixture (#273)', () {
      write('test/fixtures/app/pubspec.yaml', 'name: fx\n');
      write('test/fixtures/app/lib/main.dart', 'void main() {}\n');

      final result = run(['--map']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stdout,
          contains('Packages: `demo` at `.`\n'
              'Entry points: `lib/main.dart`\n'));
    });

    for (final (args, error) in [
      (['--map', '--exit-if-changed'], 'so it needs --write <file>'),
      (
        ['--map', '--write', '-', '--exit-if-changed'],
        'so it needs --write <file>'
      ),
    ]) {
      test('refuses ${args.join(' ')}', () {
        final result = run(args);

        expect(result.exitCode, 1);
        expect(result.stderr, contains(error));
      });
    }
  });

  group('--setup-agent (#300)', () {
    File at(String path) => File('${temp.path}/$path');
    Map<String, Object?> document(ProcessResult result) =>
        jsonDecode(result.stdout as String) as Map<String, Object?>;
    List<String> changed(ProcessResult result) => [
          for (final entry in document(result)['changed'] as List)
            (entry as Map)['path'] as String,
        ];
    const written = ['AGENTS.md', '.claude/settings.json', '.mcp.json'];

    test('says what it would write, and writes it with --apply', () {
      final preview = run(['--setup-agent']);

      expect(preview.exitCode, 0, reason: '${preview.stderr}');
      for (final path in written) {
        expect(preview.stdout, contains('Would write $path:\n'));
        expect(at(path).existsSync(), isFalse, reason: path);
      }
      expect(preview.stdout, contains('+## Dart imports (tidy_imports)\n'));

      final result = run(['--setup-agent', '--apply']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      for (final path in written) {
        expect(result.stdout, contains('Wrote $path'));
      }
      // The block and the hook are the ones docs/agents.md gives to paste.
      final docs = File('docs/agents.md').readAsStringSync();
      final block =
          RegExp(r'```markdown\n(.*?)```', dotAll: true).firstMatch(docs)![1]!;
      expect(at('AGENTS.md').readAsStringSync(),
          '<!-- tidy_imports:agent -->\n$block<!-- /tidy_imports:agent -->\n');
      final hook = RegExp(r'^ *"command": ("f=.*")$', multiLine: true)
          .firstMatch(docs)![1]!;
      expect(jsonDecode(hook), sortHook);
      final settings =
          jsonDecode(at('.claude/settings.json').readAsStringSync());
      expect(settings, {
        'hooks': {
          'PostToolUse': [
            {
              'matcher': 'Edit|Write',
              'hooks': [
                {'type': 'command', 'command': sortHook},
              ],
            },
          ],
        },
      });
      expect(jsonDecode(at('.mcp.json').readAsStringSync()), {
        'mcpServers': {
          'tidy_imports': {
            'command': 'dart',
            'args': ['run', 'tidy_imports', '--mcp'],
          },
        },
      });
    });

    test('a second run changes nothing', () {
      expect(run(['--setup-agent', '--apply']).exitCode, 0);
      final before = {
        for (final path in written) path: at(path).readAsStringSync()
      };

      final again = run(['--setup-agent', '--apply', '--format=json']);

      expect(again.exitCode, 0, reason: '${again.stderr}');
      expect(document(again)['mode'], 'setup-agent');
      expect(changed(again), isEmpty);
      for (final path in written) {
        expect(at(path).readAsStringSync(), before[path], reason: path);
      }
      expect(run(['--setup-agent', '--exit-if-changed']).exitCode, 0);
    });

    test('merges into the files there, and keeps what they hold', () {
      at('CLAUDE.md').writeAsStringSync('# Notes\r\n\r\nBe kind.\r\n');
      const settings = '{\n'
          '    "permissions": {\n'
          '        "allow": [\n'
          '            "Bash(git status)"\n'
          '        ]\n'
          '    },\n'
          '    "hooks": {\n'
          '        "PostToolUse": [\n'
          '            {\n'
          '                "matcher": "Bash",\n'
          '                "hooks": [\n'
          '                    {\n'
          '                        "type": "command",\n'
          '                        "command": "true"\n'
          '                    }\n'
          '                ]\n'
          '            }\n'
          '        ]\n'
          '    }\n'
          '}\n';
      at('.claude/settings.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(settings);
      // Another server, and one that runs tidy_imports under its own name.
      const mcp = '{\n'
          '  "mcpServers": {\n'
          '    "other": {\n'
          '      "command": "other"\n'
          '    },\n'
          '    "imports": {\n'
          '      "command": "dart",\n'
          '      "args": [\n'
          '        "run",\n'
          '        "tidy_imports",\n'
          '        "--mcp"\n'
          '      ]\n'
          '    }\n'
          '  }\n'
          '}\n';
      at('.mcp.json').writeAsStringSync(mcp);

      final result = run(['--setup-agent', '--apply', '--write', 'CLAUDE.md']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stderr, isEmpty);
      expect(at('AGENTS.md').existsSync(), isFalse);
      expect(
          at('CLAUDE.md').readAsStringSync(),
          allOf(
              startsWith('# Notes\r\n\r\nBe kind.\r\n\r\n'
                  '<!-- tidy_imports:agent -->\r\n'),
              endsWith('<!-- /tidy_imports:agent -->\r\n')));
      // In the file's four spaces, after the hook it had, which is kept.
      final merged = at('.claude/settings.json').readAsStringSync();
      final kept = settings.substring(0, settings.lastIndexOf('            }'));
      expect(
          merged,
          startsWith('$kept            },\n            {\n'
              '                "matcher": "Edit|Write",\n'));
      expect((jsonDecode(merged) as Map)['permissions'], {
        'allow': ['Bash(git status)']
      });
      expect(at('.mcp.json').readAsStringSync(), mcp);
      expect(result.stdout, contains('.mcp.json is up to date'));
    });

    test('leaves the hook and the block 3.0 had people paste, and says so', () {
      // No marker lines, and the hook from before #299.
      const pasted = '# Agents\n\n## Dart imports (tidy_imports)\n\n'
          '- After editing Dart files, run `dart run tidy_imports <files>`.\n';
      at('AGENTS.md').writeAsStringSync(pasted);
      final settings = jsonEncode({
        'hooks': {
          'PostToolUse': [
            {
              'matcher': 'Edit|Write',
              'hooks': [
                {
                  'type': 'command',
                  'command':
                      r'''f=$(jq -r '.tool_input.file_path'); case "$f" in *.dart) dart run tidy_imports "$f" ;; esac''',
                },
              ],
            },
          ],
        },
      });
      at('.claude/settings.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(settings);

      final result = run(['--setup-agent', '--apply']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
          result.stderr,
          contains('Warning: AGENTS.md has a "## Dart imports (tidy_imports)" '
              'section outside the'));
      expect(
          result.stderr,
          contains('Warning: .claude/settings.json has a PostToolUse hook '
              'that runs tidy_imports, but not the one --setup-agent writes, '
              'so it was left as it is.'));
      expect(result.stdout, isNot(contains('up to date')));
      expect(result.stdout, contains('Wrote .mcp.json'));
      expect(at('AGENTS.md').readAsStringSync(), pasted);
      expect(at('.claude/settings.json').readAsStringSync(), settings);
      // The block it cannot vouch for fails the check.
      expect(run(['--setup-agent', '--exit-if-changed']).exitCode, 1);
    });

    test('--dry-run writes nothing, and the JSON holds each diff', () {
      final result =
          run(['--setup-agent', '--apply', '--dry-run', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(changed(result), written);
      for (final entry in document(result)['changed'] as List) {
        expect((entry as Map)['diff'], startsWith('--- a/${entry['path']}\n'));
      }
      for (final path in written) {
        expect(at(path).existsSync(), isFalse, reason: path);
      }
      expect(Directory('${temp.path}/.claude').existsSync(), isFalse);
    });

    test('--exit-if-changed fails on a stale block and writes nothing', () {
      at('AGENTS.md').writeAsStringSync(
          '<!-- tidy_imports:agent -->\nold\n<!-- /tidy_imports:agent -->\n');

      final result = run(['--setup-agent', '--exit-if-changed']);

      expect(result.exitCode, 1);
      expect(result.stderr,
          contains('the tidy_imports block in AGENTS.md is out of date'));
      expect(at('AGENTS.md').readAsStringSync(), contains('\nold\n'));
      expect(at('.mcp.json').existsSync(), isFalse);
    });

    test('a file that does not parse stops it before anything is written', () {
      at('.mcp.json').writeAsStringSync('{"mcpServers": {,}}\n');

      final result = run(['--setup-agent', '--apply']);

      expect(result.exitCode, 1);
      expect(result.stderr, startsWith('Error: .mcp.json is not valid JSON'));
      expect(result.stderr, contains('nothing was written'));
      expect(at('AGENTS.md').existsSync(), isFalse);
      expect(at('.claude/settings.json').existsSync(), isFalse);
    });

    test('writes nothing outside the project or through a link', () {
      final outside = Directory.systemTemp.createTempSync('tidy_setup_link_');
      addTearDown(() => outside.deleteSync(recursive: true));

      final above = run(['--setup-agent', '--apply', '--write', '../A.md']);
      expect(above.exitCode, 1);
      expect(above.stderr, contains('writes only inside the project'));

      try {
        Link('${temp.path}/.claude').createSync(outside.path);
      } on FileSystemException {
        markTestSkipped('this platform does not allow creating a link here');
        return;
      }
      final linked = run(['--setup-agent', '--apply']);

      expect(linked.exitCode, 1);
      expect(
          linked.stderr,
          startsWith('Error: .claude/settings.json is outside the project or '
              'reached through a link'));
      expect(outside.listSync(), isEmpty);
      expect(at('AGENTS.md').existsSync(), isFalse);
    });
  });

  group('--sort-pubspec', () {
    File pubspec() => File('${temp.path}/pubspec.yaml');

    test('keeps a git dependency whole across a blank line', () {
      pubspec().writeAsStringSync('''
name: demo
dependencies:
  zeta:
    git:
      url: https://example.com/zeta.git

      ref: main
  alpha: ^1.0.0
''');
      libFile('main.dart').writeAsStringSync(sorted);

      expect(run(['--sort-pubspec']).exitCode, 0);
      final second = run(['--sort-pubspec', '--exit-if-changed']);
      expect(second.exitCode, 0,
          reason: 'the pubspec it wrote has to parse, and read as sorted');
      expect(
          pubspec().readAsStringSync(),
          startsWith('name: demo\n'
              'dependencies:\n  alpha: ^1.0.0\n  zeta:\n'));
    });

    test('a sorted pubspec without a final newline passes', () {
      pubspec().writeAsStringSync(
          'name: demo\ndependencies:\n  a: ^1.0.0\n  b: ^1.0.0');
      libFile('main.dart').writeAsStringSync(sorted);

      final result = run(['--sort-pubspec', '--exit-if-changed']);

      expect(result.exitCode, 0);
      expect(result.stdout, isNot(contains('pubspec.yaml')));
    });

    test('sorts a pubspec holding .inf and .nan (#150)', () {
      pubspec().writeAsStringSync('name: demo\ndependencies:\n  zeta: any\n'
          '  alpha: any\nmy_tool:\n  timeout: .inf\n  ratio: .nan\n');
      libFile('main.dart').writeAsStringSync(sorted);

      final result = run(['--sort-pubspec']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(pubspec().readAsStringSync(),
          contains('dependencies:\n  alpha: any\n  zeta: any\n'));
    });

    test('warns about a section an alias holds back, and passes (#151)', () {
      const yaml = 'name: demo\nenvironment:\n  sdk: ^3.5.0\n'
          'dependencies:\n  zeta: &v ^1.0.0\n  alpha: *v\n';
      pubspec().writeAsStringSync(yaml);
      libFile('main.dart').writeAsStringSync(sorted);

      for (final args in [
        ['--sort-pubspec'],
        ['--sort-pubspec', '--exit-if-changed'],
      ]) {
        final result = run(args);

        expect(result.exitCode, 0, reason: '$args ${result.stderr}');
        expect(result.stderr, contains('alias in `dependencies`'));
        expect(result.stderr, isNot(contains('could not be read')));
      }
      expect(pubspec().readAsStringSync(), yaml);
    });
  });

  group('--sort-pubspec in a sub-package (#74)', () {
    const deps = 'dependencies:\n  b: any\n  a: any\n';
    const sortedDeps = 'dependencies:\n  a: any\n  b: any\n';
    File at(String path, String content) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    // A run covers a package through a Dart file of it.
    File package(String dir, String pubspec) {
      at('$dir/lib/a.dart', 'void a() {}\n');
      return at('$dir/pubspec.yaml', pubspec);
    }

    setUp(() => libFile('main.dart').writeAsStringSync(sorted));

    test('is sorted from the root, under its own config when it has one', () {
      final root = at('pubspec.yaml', '''
name: demo
tidy_imports:
  sort_pubspec: true
  ignored_files:
    - ^/packages/legacy/
$deps''');
      final core = package('packages/core', 'name: core\n$deps');
      // Its own config says no, as a run inside it would read.
      final util = package('packages/util', 'name: util\n$deps');
      at('packages/util/tidy_imports.yaml', 'sort_pubspec: false\n');
      final legacy = package('packages/legacy', 'name: legacy\n$deps');
      const bom = [0xEF, 0xBB, 0xBF];
      at('packages/win/lib/a.dart', 'void a() {}\n');
      final win = File('${temp.path}/packages/win/pubspec.yaml')
        ..createSync(recursive: true)
        ..writeAsBytesSync([
          ...bom,
          ...utf8.encode('name: win\n$deps'.replaceAll('\n', '\r\n')),
        ]);

      final result = run();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Sorted packages/core/pubspec.yaml'));
      expect(root.readAsStringSync(), endsWith(sortedDeps));
      expect(core.readAsStringSync(), 'name: core\n$sortedDeps');
      expect(util.readAsStringSync(), 'name: util\n$deps');
      expect(legacy.readAsStringSync(), 'name: legacy\n$deps',
          reason: "the root's ignored_files leave it out");
      expect(win.readAsBytesSync(), [
        ...bom,
        ...utf8.encode('name: win\n$sortedDeps'.replaceAll('\n', '\r\n')),
      ]);
    });

    test('a sort that would change what it says is refused there too', () {
      const misread = 'name: core\ndependencies:\n  b:\n  - x\n  a: any\n';
      final core = package('packages/core', misread);

      final result = run(['--sort-pubspec']);

      expect(result.exitCode, 1);
      expect(result.stderr,
          contains('Error: packages/core/pubspec.yaml is laid out in a way'));
      expect(core.readAsStringSync(), misread);
    });

    test('--dry-run and --exit-if-changed report it and write nothing', () {
      final core = package('packages/core', 'name: core\n$deps');

      final dry = run(['--sort-pubspec', '--dry-run']);
      expect(dry.exitCode, 0, reason: '${dry.stderr}');
      expect(dry.stdout, contains('Would sort packages/core/pubspec.yaml'));

      final check = run(['--sort-pubspec', '--exit-if-changed']);
      expect(check.exitCode, 1);
      expect(
          check.stdout, contains('Needs sorting: packages/core/pubspec.yaml'));
      expect(check.stderr, contains('1 file(s) are not sorted'));
      expect(core.readAsStringSync(), 'name: core\n$deps');
    });

    test('a package the run does not cover is not read (#84)', () {
      final core = package('packages/core', 'name: core\n$deps');
      at('packages/core/tidy_imports.yaml',
          'sort_export: true\nsort_pubspec: true\n');

      final check =
          run(['--strict-config', '--exit-if-changed', 'lib/main.dart']);
      expect(check.exitCode, 0, reason: '${check.stdout}${check.stderr}');
      expect(check.stderr, isNot(contains('packages/core')));

      expect(run(['--sort-pubspec', 'lib/main.dart']).exitCode, 0);
      expect(core.readAsStringSync(), 'name: core\n$deps');

      // Covered, it is sorted under --ignore-config too, by the flag alone.
      expect(run(['--ignore-config', '--sort-pubspec']).exitCode, 0);
      expect(core.readAsStringSync(), 'name: core\n$sortedDeps');
    });

    test('a package include_files brings in is covered (#85)', () {
      at(
          'pubspec.yaml',
          'name: demo\ntidy_imports:\n  include_files:\n'
              '    - ^/apps/\n');
      final mobile = package('apps/mobile', 'name: mobile\n$deps');
      at('apps/mobile/tidy_imports.yaml', 'sort_pubspec: true\n');

      final check = run(['--exit-if-changed']);
      expect(check.exitCode, 1);
      expect(check.stdout, contains('Needs sorting: apps/mobile/pubspec.yaml'));
      expect(mobile.readAsStringSync(), 'name: mobile\n$deps');

      expect(run().exitCode, 0);
      expect(mobile.readAsStringSync(), 'name: mobile\n$sortedDeps');
    });
  });

  test('--remove-unused --exit-if-changed fails on an unused import', () {
    File('${temp.path}/pubspec.yaml').writeAsStringSync(
        'name: demo\nenvironment:\n  sdk: ">=3.0.0 <4.0.0"\n');
    final got = Process.runSync(
      Platform.resolvedExecutable,
      ['pub', 'get', '--offline'],
      workingDirectory: temp.path,
    );
    expect(got.exitCode, 0, reason: '${got.stderr}');
    const unused = "// Dart imports:\nimport 'dart:async';\n\nvoid main() {}\n";
    final file = libFile('main.dart')..writeAsStringSync(unused);

    final result = run(['--remove-unused', '--exit-if-changed']);

    expect(result.exitCode, 1,
        reason: '`dart fix --dry-run` exits 0 either way, so the gate passed '
            'on a file the next real run would change');
    expect(result.stderr, contains('Unused imports found'));
    expect(file.readAsStringSync(), unused);
  });

  // A send that fails kills the analysis server. The program is compiled, so
  // that it takes `dart` from PATH, where a script writes down how it was
  // started. The order counts: Dart 3.0 refuses the option before the command.
  test('the SDK commands it starts send no telemetry (#447)', () {
    final exe = '${build.path}/tidy_imports_exe';
    final compiled = Process.runSync(Platform.resolvedExecutable,
        ['compile', 'exe', 'bin/tidy_imports.dart', '-o', exe]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    final log = File('${temp.path}/dart.log');
    final fake = File('${temp.path}/dart')
      ..writeAsStringSync('#!/bin/sh\n'
          'echo "\$*" >> "${log.path}"\n'
          'echo \'{"version":1,"diagnostics":[]}\'\n');
    expect(Process.runSync('chmod', ['+x', fake.path]).exitCode, 0);
    libFile('a.dart').writeAsStringSync('class Foo {}\n');

    for (final mode in ['--remove-unused', '--add-missing']) {
      final result = Process.runSync(exe, [mode, '--dry-run'],
          workingDirectory: temp.path,
          environment: {
            'PATH': '${temp.path}:${Platform.environment['PATH']}'
          });
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    expect(log.readAsLinesSync(), [
      'fix --suppress-analytics --dry-run --code=unused_import',
      'analyze --suppress-analytics --format=json',
    ]);
  }, testOn: '!windows');

  group('--add-missing (#297)', () {
    // What `dart analyze --format=json` reports, recorded: the run reads it
    // from here instead of running the analyzer.
    late File analyzed;
    setUp(() => analyzed = File('${temp.path}/analyze.json'));

    /// Records that the analyzer reports each of [names] as undefined where
    /// it is first written in lib/b.dart.
    void analyzerSays(List<String> names) {
      final lines = libFile('b.dart').readAsLinesSync();
      Map<String, Object> at(String name) {
        final line = lines.indexWhere((line) => line.contains(name));
        return {
          'code': 'undefined_identifier',
          'location': {
            'file': 'lib/b.dart',
            'range': {
              'start': {
                'offset': 0,
                'line': line + 1,
                'column': lines[line].indexOf(name) + 1,
              },
              'end': {'offset': name.length},
            },
          },
        };
      }

      analyzed.writeAsStringSync(jsonEncode({
        'version': 1,
        'diagnostics': [for (final name in names) at(name)],
      }));
    }

    ProcessResult addMissing([List<String> args = const []]) => Process.runSync(
          Platform.resolvedExecutable,
          [cli, '--add-missing', ...args],
          workingDirectory: temp.path,
          environment: {'TIDY_IMPORTS_ANALYZE_REPORT': analyzed.path},
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );

    const uses = "import 'dart:io';\n\nvoid run() => print([Foo(), stdin]);\n";

    test('imports the one project file that declares a name, then sorts', () {
      libFile('a.dart').writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')..writeAsStringSync(uses);
      analyzerSays(['Foo']);

      final result = addMissing();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file.readAsStringSync(), '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'a.dart';

void run() => print([Foo(), stdin]);
''');
      expect(result.stdout, contains("lib/b.dart:3  Foo  import 'a.dart';"));
    });

    test('writes the import in the form the flags ask for', () {
      libFile('src/a.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')..writeAsStringSync(uses);
      analyzerSays(['Foo']);

      expect(addMissing(['--package-imports']).exitCode, 0);
      expect(file.readAsStringSync(),
          contains("import 'package:demo/src/a.dart';\n"));

      file.writeAsStringSync(uses);
      expect(addMissing(['--relative-imports']).exitCode, 0);
      expect(file.readAsStringSync(), contains("import 'src/a.dart';\n"));
    });

    test('adds no import of a part that no library parts (#389)', () {
      libFile('a.dart')
          .writeAsStringSync("part of 'c.dart';\n\nclass Foo {}\n");
      libFile('c.dart').writeAsStringSync('class C {}\n');
      final file = libFile('b.dart')..writeAsStringSync(uses);
      analyzerSays(['Foo']);

      final result = addMissing(['--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file.readAsStringSync(), isNot(contains('a.dart')));
      final document = jsonDecode(result.stdout as String) as Map;
      expect(document['added'], isEmpty);
      expect((document['notAdded'] as List).single['reason'],
          'no import reaches lib/a.dart: it is a part that no library parts');
    });

    group('from another package (#432)', () {
      void core(String path, String content) =>
          File('${temp.path}/packages/core/$path')
            ..createSync(recursive: true)
            ..writeAsStringSync(content);
      setUp(() {
        core('pubspec.yaml', 'name: core\n');
        core('lib/src/a.dart', 'class Foo {}\n');
      });

      test('imports the public library that exports the name', () {
        core('lib/src/all.dart', "export 'a.dart';\n");
        core('lib/core.dart', "export 'src/all.dart';\n");
        final file = libFile('b.dart')..writeAsStringSync(uses);
        analyzerSays(['Foo']);

        final result = addMissing(['--format=json']);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(file.readAsStringSync(),
            contains("import 'package:core/core.dart';\n"));
        final document = jsonDecode(result.stdout as String) as Map;
        expect((document['added'] as List).single['target'],
            'packages/core/lib/core.dart');
      });

      for (final (what, barrel, source, reason) in [
        (
          'no public library exports the name',
          "export 'src/a.dart' hide Foo;\n",
          uses,
          'no public library of core exports Foo: '
              'packages/core/lib/src/a.dart is private to that package',
        ),
        (
          'the file imports that library already',
          "export 'src/a.dart';\n",
          "import 'package:core/core.dart' as c;\n\nfinal foo = Foo();\n",
          'it imports packages/core/lib/core.dart already: a show, a hide or '
              'a prefix keeps Foo out',
        ),
      ]) {
        test('adds nothing when $what', () {
          core('lib/core.dart', barrel);
          libFile('b.dart').writeAsStringSync(source);
          analyzerSays(['Foo']);

          final result = addMissing(['--format=json']);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          final document = jsonDecode(result.stdout as String) as Map;
          expect(document['added'], isEmpty);
          final notAdded = (document['notAdded'] as List).single as Map;
          expect(notAdded['reason'], reason);
          expect(notAdded['candidates'], ['packages/core/lib/src/a.dart']);
        });
      }
    });

    test('lists a name several files or none declare, and adds nothing', () {
      libFile('a.dart').writeAsStringSync('class Foo {}\n');
      libFile('c.dart').writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')
        ..writeAsStringSync('void run() => [Foo(), Bar()];\n');
      analyzerSays(['Foo', 'Bar']);

      final result = addMissing(['--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file.readAsStringSync(), 'void run() => [Foo(), Bar()];\n');
      final document = jsonDecode(result.stdout as String) as Map;
      expect(document['added'], isEmpty);
      expect(document['changed'], isEmpty);
      expect(document['notAdded'], [
        {
          'path': 'lib/b.dart',
          'line': 1,
          'name': 'Foo',
          'reason': '2 project files declare Foo: import the one you mean',
          'candidates': ['lib/a.dart', 'lib/c.dart'],
        },
        {
          'path': 'lib/b.dart',
          'line': 1,
          'name': 'Bar',
          'reason': 'no project file, dart: library or dependency declares '
              'Bar at its top level: it may be an extension member or a typo',
          'candidates': [],
        },
      ]);
    });

    test('--dry-run --diff writes nothing, and the JSON lists the import', () {
      libFile('a.dart').writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')..writeAsStringSync(uses);
      analyzerSays(['Foo']);

      final result = addMissing(['--dry-run', '--diff', '--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file.readAsStringSync(), uses);
      final document = jsonDecode(result.stdout as String) as Map;
      expect(document['mode'], 'dry-run');
      expect(document['added'], [
        {
          'path': 'lib/b.dart',
          'line': 3,
          'name': 'Foo',
          'target': 'lib/a.dart',
          'directive': "import 'a.dart';",
        },
      ]);
      final changed = (document['changed'] as List).single as Map;
      expect(changed['path'], 'lib/b.dart');
      expect(changed['diff'], contains("+import 'a.dart';"));
    });

    test('a second run adds nothing', () {
      libFile('a.dart').writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')..writeAsStringSync(uses);
      analyzerSays(['Foo']);
      expect(addMissing().exitCode, 0);
      final once = file.readAsStringSync();

      // A report from before the import, read again: nothing twice.
      analyzerSays(['Foo']);
      final result = addMissing(['--format=json']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file.readAsStringSync(), once);
      final document = jsonDecode(result.stdout as String) as Map;
      expect(document['changed'], isEmpty);
      expect((document['notAdded'] as List).single['reason'],
          startsWith('it imports lib/a.dart already'));
    });

    test('imports a file the file only exports (#388)', () {
      libFile('a.dart').writeAsStringSync('class Foo {}\n');
      final file = libFile('b.dart')
        ..writeAsStringSync("export 'a.dart';\n\nFoo make() => Foo();\n");
      analyzerSays(['Foo']);

      final result = addMissing();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file.readAsStringSync(), contains("import 'a.dart';\n"));
    });

    test('a report that is not the analyzer\'s stops the run', () {
      final file = libFile('b.dart')..writeAsStringSync(uses);
      analyzed.writeAsStringSync('Analyzing demo...\n');

      final result = addMissing();

      expect(result.exitCode, 1);
      expect(result.stderr, contains('`dart analyze` gave no report'));
      expect(file.readAsStringSync(), uses);
    });
  });

  group('--add-missing from dependencies (#313)', () {
    late File analyzed;
    setUp(() {
      fakeDependencies();
      // The project does not declare Client here: the packages do.
      File('${temp.path}/lib/client.dart').deleteSync();
      analyzed = File('${temp.path}/analyze.json');
    });

    /// Records that the analyzer reports [name] as undefined in [path].
    void analyzerSays(String name, {String path = 'lib/b.dart'}) {
      final lines = File('${temp.path}/$path').readAsLinesSync();
      final line = lines.indexWhere((line) => line.contains(name));
      analyzed.writeAsStringSync(jsonEncode({
        'version': 1,
        'diagnostics': [
          {
            'code': 'undefined_identifier',
            'location': {
              'file': path,
              'range': {
                'start': {
                  'offset': 0,
                  'line': line + 1,
                  'column': lines[line].indexOf(name) + 1,
                },
                'end': {'offset': name.length},
              },
            },
          },
        ],
      }));
    }

    ProcessResult addMissing() => Process.runSync(
          Platform.resolvedExecutable,
          [cli, '--add-missing', '--format=json'],
          workingDirectory: temp.path,
          environment: {'TIDY_IMPORTS_ANALYZE_REPORT': analyzed.path},
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );

    Map<String, Object?> document(ProcessResult result) {
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return jsonDecode(result.stdout as String) as Map<String, Object?>;
    }

    test('imports the one dart: library that declares a name, filed right', () {
      final file = libFile('b.dart')
        ..writeAsStringSync('void run() => Completer<int>();\n');
      analyzerSays('Completer');

      final added = document(addMissing())['added'] as List;

      expect((added.single as Map)['directive'], "import 'dart:async';");
      expect(file.readAsStringSync(), '''
// Dart imports:
import 'dart:async';

void run() => Completer<int>();
''');
      // The sort that follows has nothing to change.
      expect(run(['--exit-if-changed']).exitCode, 0);
    });

    test('imports the one package the pubspec lists, by its public library',
        () {
      final file = libFile('b.dart')..writeAsStringSync('var c = Hidden();\n');
      analyzerSays('Hidden');

      final added = document(addMissing())['added'] as List;

      expect((added.single as Map)['target'], 'package:http/browser.dart');
      expect(file.readAsStringSync(), '''
// Package imports:
import 'package:http/browser.dart';

var c = Hidden();
''');
    });

    test('a name two packages declare is listed, and nothing is added', () {
      // Both are in the pubspec now.
      File('${temp.path}/pubspec.yaml').writeAsStringSync(
          'name: demo\ndependencies:\n  http: any\n  collection_x: any\n');
      final file = libFile('b.dart')..writeAsStringSync('var c = Client();\n');
      analyzerSays('Client');

      final result = document(addMissing());

      expect(result['added'], isEmpty);
      expect((result['notAdded'] as List).single, {
        'path': 'lib/b.dart',
        'line': 1,
        'name': 'Client',
        'reason': '2 packages declare Client: import the one you mean',
        'candidates': [
          'package:collection_x/collection_x.dart',
          'package:http/http.dart',
        ],
      });
      expect(file.readAsStringSync(), 'var c = Client();\n');
    });

    test('a name only a transitive package declares is never added', () {
      final file = libFile('b.dart')..writeAsStringSync('var l = Lazy();\n');
      analyzerSays('Lazy');

      final result = document(addMissing());

      expect(result['added'], isEmpty);
      final reason = (result['notAdded'] as List).single as Map;
      expect(reason['reason'], contains('not in your pubspec'));
      expect(reason['candidates'], ['collection_x']);
      expect(file.readAsStringSync(), 'var l = Lazy();\n');
    });

    test('imports a name of dart:ui from Flutter', () {
      fakeFlutter();
      libFile('b.dart').writeAsStringSync('var c = Color();\n');
      analyzerSays('Color');

      final added = document(addMissing())['added'] as List;

      expect((added.single as Map)['directive'],
          "import 'package:flutter/painting.dart';");
    });

    test('a workspace member gets no import from another\'s dependency', () {
      workspaceMember();
      final file = File('${temp.path}/packages/one/lib/b.dart')
        ..writeAsStringSync('var c = Hidden();\n');
      analyzerSays('Hidden', path: 'packages/one/lib/b.dart');

      final result = document(addMissing());

      expect(result['added'], isEmpty);
      final reason = (result['notAdded'] as List).single as Map;
      expect(reason['reason'], contains('not in your pubspec'));
      expect(reason['candidates'], ['http']);
      expect(file.readAsStringSync(), 'var c = Hidden();\n');
    });

    test('a dev dependency is imported in test/, and never in lib/', () {
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\ndev_dependencies:\n  http: any\n');
      libFile('b.dart').writeAsStringSync('var c = Hidden();\n');
      analyzerSays('Hidden');

      final result = document(addMissing());

      expect(result['added'], isEmpty);
      final reason = (result['notAdded'] as List).single as Map;
      expect(reason['reason'], contains('only in your dev_dependencies'));
      expect(reason['candidates'], ['http']);

      File('${temp.path}/test/b_test.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('var c = Hidden();\n');
      analyzerSays('Hidden', path: 'test/b_test.dart');

      final added = document(addMissing())['added'] as List;
      expect((added.single as Map)['target'], 'package:http/browser.dart');
    });

    test('the project\'s own file wins over a package\'s', () {
      File('${temp.path}/lib/client.dart')
          .writeAsStringSync('class Client {}\n');
      final file = libFile('b.dart')..writeAsStringSync('var c = Client();\n');
      analyzerSays('Client');

      final added = document(addMissing())['added'] as List;

      expect((added.single as Map)['target'], 'lib/client.dart');
      expect(file.readAsStringSync(), contains("import 'client.dart';\n"));
    });

    test('a name imported already, by its package, says so', () {
      final file = libFile('b.dart')
        ..writeAsStringSync("import 'package:http/browser.dart' hide Hidden;\n"
            '\nvar c = Hidden();\n');
      analyzerSays('Hidden');

      final result = document(addMissing());

      expect(result['added'], isEmpty);
      expect(((result['notAdded'] as List).single as Map)['reason'],
          startsWith('it imports package:http/browser.dart already'));
      expect(file.readAsStringSync(), contains('hide Hidden'));
    });
  });

  group('config diagnostics', () {
    File configFile() => File('${temp.path}/tidy_imports.yaml');

    test('a config wrapped in tidy_imports: takes effect, with a warning', () {
      final file = libFile('main.dart')..writeAsStringSync(unsorted);
      configFile().writeAsStringSync('tidy_imports:\n  emojis: true\n');

      final result = run();

      expect(result.exitCode, 0);
      expect(
        file.readAsStringSync(),
        contains('🎯'),
        reason: 'the point of accepting the envelope is that the options '
            'inside it are obeyed — a warning that changed nothing would be '
            'the silent failure with extra text on top',
      );
      expect(result.stderr, contains('tidy_imports:'));
    });

    test('a misspelled option warns and names the option it almost is', () {
      libFile('main.dart').writeAsStringSync(unsorted);
      configFile().writeAsStringSync('sort_export: true\n');

      final result = run();

      expect(result.exitCode, 0);
      expect(result.stderr, contains('sort_exports'));
    });

    test('--strict-config turns the warning into a refusal', () {
      final file = libFile('main.dart')..writeAsStringSync(unsorted);
      configFile().writeAsStringSync('sort_export: true\n');

      final result = run(['--strict-config']);

      expect(result.exitCode, 1);
      expect(
        file.readAsStringSync(),
        unsorted,
        reason: 'a refusal that had already rewritten the project would be a '
            'strange kind of refusal',
      );
    });

    test('a config that does not parse warns and runs on the defaults', () {
      final file = libFile('main.dart')..writeAsStringSync(unsorted);
      configFile().writeAsStringSync('emojis: true\n  bad_indent: nope\n');

      final result = run();

      expect(result.exitCode, 0);
      expect(result.stderr, contains('not valid YAML'));
      expect(result.stderr, isNot(contains('package:yaml')));
      expect(file.readAsStringSync(), sorted);
    });

    test('--strict-config refuses a config that does not parse', () {
      final file = libFile('main.dart')..writeAsStringSync(unsorted);
      configFile().writeAsStringSync('emojis: true\n  bad_indent: nope\n');

      final result = run(['--strict-config']);

      expect(result.exitCode, 1);
      expect(result.stderr, contains('not valid YAML'));
      expect(
        file.readAsStringSync(),
        unsorted,
        reason: 'it refuses before the first file is touched',
      );
    });

    test('--strict-config passes on a config it understands', () {
      libFile('main.dart').writeAsStringSync(unsorted);
      configFile().writeAsStringSync('emojis: true\n');

      expect(run(['--strict-config']).exitCode, 0);
    });

    test('--ignore-config has no config to complain about', () {
      libFile('main.dart').writeAsStringSync(unsorted);
      configFile().writeAsStringSync('sort_export: true\n');

      final result = run(['--ignore-config']);

      expect(result.exitCode, 0);
      expect(result.stderr, isNot(contains('sort_exports')));
    });
  });
}

/// A file on a disk that fills up mid-write: the write empties it, then fails.
class _FullDisk implements File {
  List<int> bytes;

  _FullDisk(this.bytes);

  // No file there, so no link: rewrite checks for one first.
  @override
  String get path => 'full-disk';

  @override
  Uint8List readAsBytesSync() => Uint8List.fromList(bytes);

  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    bytes = utf8.encode(contents).take(2).toList();
    throw const FileSystemException('No space left on device');
  }

  @override
  void writeAsBytesSync(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) =>
      this.bytes = [...bytes];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
