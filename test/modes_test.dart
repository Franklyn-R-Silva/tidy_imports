@Timeout(Duration(minutes: 3))
library;

// Dart imports:
import 'dart:io';

// Package imports:
import 'package:test/test.dart';

/// Every run mode against every other, and against every option and format.
///
/// The command line is checked before pubspec.yaml is read, so a run in a
/// folder without one says either why it refuses the line or that there is no
/// pubspec.yaml. A compiled kernel starts in a tenth of the time `dart run`
/// takes, which keeps some 400 runs fast.
void main() {
  const sortOptions = [
    '--emojis',
    '--no-comments',
    '--no-blank-lines',
    '--sort-exports',
    '--remove-duplicates',
    '--flat',
    '--relative-imports',
    '--package-imports',
    '--no-rewrite-exports',
    '--attach-comments',
    '--group-by-folder',
    '--group-by-folder-depth=1',
    '--separate-relative-imports',
    '--test-imports',
  ];
  const config = ['--ignore-config', '--strict-config'];
  // Each mode: what it needs to run, and what else it takes.
  const modes = <String, (List<String>, Set<String>)>{
    'sort': (
      [],
      {
        ...sortOptions,
        ...config,
        '--sort-pubspec',
        '--remove-unused',
        '--add-missing',
        '--exit-if-changed',
        '--dry-run',
        '--diff',
        '--format=text',
        '--format=json',
        '--format=github',
        'lib/b.dart',
      },
    ),
    'stdin': (['--stdin=lib/a.dart'], {...sortOptions, ...config, '--dry-run'}),
    'doctor': (
      ['--doctor'],
      {
        '--strict-config',
        '--exit-if-changed',
        '--dry-run',
        '--apply',
        '--format=text',
        '--format=json',
      },
    ),
    'report': (
      ['--report'],
      {
        ...config,
        '--exit-if-changed',
        '--feature-depth=2',
        '--since=main',
        '--short',
        '--format=text',
        '--format=mermaid',
        '--format=dot',
        '--format=json',
        '--format=sarif',
        'lib/b.dart',
      },
    ),
    'move': (
      ['--move', 'lib/a.dart', 'lib/c.dart'],
      {
        ...sortOptions,
        ...config,
        '--dry-run',
        '--diff',
        '--format=text',
        '--format=json',
        'lib/b.dart',
      },
    ),
    'moves': (
      ['--moves', 'moves.txt'],
      {
        ...sortOptions,
        ...config,
        '--dry-run',
        '--diff',
        '--format=text',
        '--format=json',
      },
    ),
    'extract': (
      ['--extract', 'A', 'lib/c.dart'],
      {
        ...sortOptions,
        ...config,
        '--dry-run',
        '--diff',
        '--format=text',
        '--format=json',
        'lib/b.dart',
      },
    ),
    'deps': (
      ['--deps', 'lib/a.dart'],
      {...config, '--depth=2', '--format=text', '--format=json', 'lib/b.dart'},
    ),
    'context': (
      ['--context', 'lib/a.dart'],
      {
        ...config,
        '--budget=9000',
        '--feature-depth=2',
        '--format=text',
        '--format=json',
      },
    ),
    'where': (
      ['--where', 'lib/a.dart'],
      {
        ...config,
        '--relative-imports',
        '--package-imports',
        '--from=lib/b.dart',
        '--format=text',
        '--format=json',
      },
    ),
    'find': (
      ['--find', 'A'],
      {
        ...config,
        '--relative-imports',
        '--package-imports',
        '--from=lib/b.dart',
        '--format=text',
        '--format=json',
        'lib/b.dart',
      },
    ),
    'uses': (
      ['--uses=A'],
      {...config, '--format=text', '--format=json'},
    ),
    'place': (
      ['--place=a_page.dart'],
      {
        ...config,
        '--feature-depth=2',
        '--feature=lib/x',
        '--format=text',
        '--format=json',
      },
    ),
    'affected': (
      ['--affected', 'lib/a.dart'],
      {
        ...config,
        '--since=main',
        '--format=text',
        '--format=json',
        '--format=paths',
        'lib/b.dart',
      },
    ),
    'why': (
      ['--why', 'lib/a.dart', 'lib/c.dart'],
      {...config, '--format=text', '--format=json', 'lib/b.dart'},
    ),
    'map': (
      ['--map'],
      {
        ...config,
        '--exit-if-changed',
        '--feature-depth=2',
        '--write=MAP.md',
        '--format=text',
        '--format=json',
      },
    ),
    'setup-agent': (
      ['--setup-agent'],
      {
        '--apply',
        '--dry-run',
        '--exit-if-changed',
        '--write=MAP.md',
        '--format=text',
        '--format=json',
      },
    ),
    'suggest-rules': (
      ['--suggest-rules'],
      {
        ...config,
        '--feature-depth=2',
        '--features',
        '--apply',
        '--dry-run',
        '--format=text',
        '--format=json',
      },
    ),
  };
  final options = {for (final (_, takes) in modes.values) ...takes};
  // A refusal of the line itself, not of what an option needs beside it.
  final refusal = RegExp(
    r'does not take|^Error: \S+ only works with|separate run modes',
    multiLine: true,
  );

  late Directory dir;
  late String kernel;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('tidy_imports_modes_');
    kernel = '${dir.path}/tidy_imports.dill';
    final compiled = Process.runSync(Platform.resolvedExecutable,
        ['compile', 'kernel', 'bin/tidy_imports.dart', '-o', kernel]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  /// Runs each command line, four at a time, and returns what each wrote to
  /// stderr and its exit code.
  Future<List<ProcessResult>> runAll(List<List<String>> lines) async => [
        for (var i = 0; i < lines.length; i += 4)
          ...await Future.wait([
            for (final args in lines.skip(i).take(4))
              Process.run(Platform.resolvedExecutable, [kernel, ...args],
                  workingDirectory: dir.path),
          ]),
      ];

  test('two modes are refused', () async {
    final names = modes.keys.where((name) => name != 'sort').toList();
    final pairs = [
      for (var i = 0; i < names.length; i++)
        for (final other in names.skip(i + 1)) (names[i], other),
    ];
    final results = await runAll([
      for (final (a, b) in pairs) [...modes[a]!.$1, ...modes[b]!.$1],
    ]);

    for (final (i, pair) in pairs.indexed) {
      expect(results[i].exitCode, 1, reason: '$pair');
      expect(results[i].stderr, contains('separate run modes'),
          reason: '$pair');
    }
  });

  for (final MapEntry(key: name, value: (needs, takes)) in modes.entries) {
    test('$name takes what it should and refuses the rest', () async {
      final asked = options.toList();
      final results = await runAll([
        for (final option in asked) [...needs, option],
      ]);

      for (final (i, option) in asked.indexed) {
        final stderr = results[i].stderr as String;
        final reason = '${[...needs, option]}: $stderr';
        if (takes.contains(option)) {
          expect(stderr, startsWith('Error: '), reason: reason);
          expect(stderr, isNot(matches(refusal)), reason: reason);
          continue;
        }
        final what = option.startsWith('--format=')
            ? option
            : option.startsWith('--')
                ? option.split('=').first.replaceFirst('--no-', '--')
                : 'a file argument';
        expect(results[i].exitCode, 1, reason: reason);
        expect(
          stderr,
          contains(name == 'sort'
              ? 'Error: $what only works with'
              : 'so it does not take $what.'),
          reason: reason,
        );
      }
    });
  }

  test('an option refuses a run without what it needs', () async {
    final needs = {
      '--diff': '--diff shows what --dry-run or --exit-if-changed would change',
      '--format=github': '--format=github marks the files that need sorting',
      '--doctor --dry-run': '--dry-run shows what --doctor --apply would write',
      '--suggest-rules --dry-run':
          '--dry-run shows what --suggest-rules --apply would write',
      '--report --short': '--short shortens the JSON of --report',
      '--setup-agent --write -': '--setup-agent --write names the instructions',
    };
    final results =
        await runAll([for (final line in needs.keys) line.split(' ')]);

    for (final (i, MapEntry(key: line, value: says)) in needs.entries.indexed) {
      expect(results[i].exitCode, 1, reason: line);
      expect(results[i].stderr, startsWith('Error: $says'), reason: line);
    }
  });
}
