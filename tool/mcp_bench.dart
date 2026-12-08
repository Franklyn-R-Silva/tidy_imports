// Dart imports:
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Times the `--mcp` tools on a generated project (#303).
///
/// Every tool call runs tidy_imports again, so it costs a whole run of its
/// mode: the config, the walk, every file read, the graph. This writes a
/// project of about `[files]` Dart files of about 5 KB — features with
/// `package:` and relative imports, a few import cycles, tests and a pub
/// workspace of three members — sorts it, commits it to git, leaves ten files
/// unsorted, and then times each tool in one MCP session (the first call and
/// the median of three more) beside the same mode run from the command line.
///
/// Run: `dart tool/mcp_bench.dart <binary> [files] [folder]`
///
/// `<binary>` is `dart compile exe bin/tidy_imports.dart -o <binary>`, so the
/// numbers leave out the VM's start. `[files]` is 2000 by default. `[folder]`,
/// absent or empty, keeps the project; without it a temporary one is deleted.
/// Peak memory is not measured here: run the binary under `/usr/bin/time -v`.
Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 3) {
    stderr.writeln('Usage: dart tool/mcp_bench.dart <binary> [files] [folder]');
    exit(64);
  }
  final binary = File(args[0]).absolute.path;
  final count = args.length > 1 ? int.parse(args[1]) : 2000;
  final keep = args.length > 2;
  final root = keep
      ? Directory(args[2]).absolute
      : Directory.systemTemp.createTempSync('tidy_imports_bench');
  // It writes thousands of files, so never into a folder that holds any.
  if (keep && root.existsSync() && root.listSync().isNotEmpty) {
    stderr.writeln('${root.path} is not empty.');
    exit(64);
  }
  try {
    await _bench(binary, root, count);
  } finally {
    if (!keep) root.deleteSync(recursive: true);
  }
}

Future<void> _bench(String binary, Directory root, int count) async {
  final written = _generate(root, count);
  final dir = root.path;
  late ProcessResult sorted;
  final sort = _time(() => sorted = _run(binary, const [], dir));
  if (sorted.exitCode != 0) {
    throw StateError('The sort failed: ${sorted.stderr}');
  }
  _git(dir, ['init', '-q']);
  _git(dir, ['add', '-A']);
  _git(dir, ['commit', '--no-verify', '-qm', 'bench']);
  // Ten files an agent just touched: unsorted, and changed since HEAD.
  final touched = [
    for (var i = 1; i <= 10; i++) 'lib/features/f$i/data/model_0.dart'
  ];
  for (final path in touched) {
    final file = File('$dir/$path');
    file.writeAsStringSync("import 'dart:io';\n${file.readAsStringSync()}");
  }
  stdout.writeln('$written Dart files in $dir; the first sort took '
      '${sort.inMilliseconds} ms.\n');

  const deep = 'lib/features/f1/domain/entity_0.dart';
  const core = 'packages/bench_core/lib/src/s_0.dart';
  final cases = <(String, Map<String, Object>, List<String>)>[
    ('import_report', {}, ['--report', '--']),
    (
      'file_deps',
      {
        'paths': [deep]
      },
      ['--deps', '--', deep]
    ),
    (
      'file_deps',
      {
        'paths': [deep],
        'depth': 'all'
      },
      ['--deps', '--depth=all', '--', deep]
    ),
    (
      'where',
      {
        'query': 'package:bench_app/features/f1/domain/entity_0.dart',
        'from': touched.last
      },
      [
        '--where=package:bench_app/features/f1/domain/entity_0.dart',
        '--from=${touched.last}'
      ],
    ),
    ('project_map', {}, ['--map']),
    (
      'affected_tests',
      {
        'paths': [core]
      },
      ['--affected', '--', core]
    ),
    ('affected_tests', {'since': 'HEAD'}, ['--affected', '--since=HEAD', '--']),
    (
      'move_files',
      {
        'from': 'lib/features/f2/domain/entity_1.dart',
        'to': 'lib/features/f2/domain/entity_one.dart'
      },
      [
        '--move',
        '--dry-run',
        '--diff',
        '--',
        'lib/features/f2/domain/entity_1.dart',
        'lib/features/f2/domain/entity_one.dart'
      ],
    ),
    (
      'check_imports',
      {
        'files': [touched.first]
      },
      ['--exit-if-changed', '--diff', '--', touched.first]
    ),
    ('check_imports', {}, ['--exit-if-changed', '--diff', '--']),
  ];

  final server = await Process.start(binary, ['--mcp'], workingDirectory: dir);
  unawaited(server.stderr.drain<void>());
  final lines = StreamIterator(
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()));
  var id = 0;
  Future<(Duration, Map<String, Object?>)> call(
      String method, Map<String, Object> params) async {
    final watch = Stopwatch()..start();
    server.stdin.writeln(jsonEncode(
        {'jsonrpc': '2.0', 'id': ++id, 'method': method, 'params': params}));
    await server.stdin.flush();
    while (await lines.moveNext()) {
      final message = jsonDecode(lines.current) as Map<String, Object?>;
      if (message['id'] == id) return (watch.elapsed, message);
    }
    throw StateError('The server closed its output.');
  }

  final (start, _) = await call('initialize', {
    'protocolVersion': '2025-11-25',
    'capabilities': <String, Object>{},
    'clientInfo': {'name': 'mcp_bench', 'version': '1'},
  });
  stdout
    ..writeln('initialize: ${start.inMilliseconds} ms\n')
    ..writeln('| Tool | Arguments | First call | Again (median of 3) '
        '| CLI (median of 3) | Answer |')
    ..writeln('|---|---|--:|--:|--:|--:|');
  for (final (tool, arguments, cli) in cases) {
    final calls = <Duration>[];
    var answer = '';
    for (var i = 0; i < 4; i++) {
      final (took, message) =
          await call('tools/call', {'name': tool, 'arguments': arguments});
      final result = message['result'] as Map<String, Object?>;
      final text =
          ((result['content'] as List).single as Map)['text'] as String;
      answer = '${(utf8.encode(text).length / 1024).toStringAsFixed(0)} KB'
          '${result['isError'] == true ? ', isError' : ''}';
      calls.add(took);
    }
    final commandLine = [
      for (var i = 0; i < 3; i++)
        _time(() => _run(binary, ['--format=json', ...cli], dir)),
    ];
    stdout.writeln('| `$tool` | `${jsonEncode(arguments)}` '
        '| ${_ms(calls.first)} | ${_ms(_median(calls.skip(1)))} '
        '| ${_ms(_median(commandLine))} | $answer |');
  }
  await server.stdin.close();
  await server.exitCode;
  // A paused subscription keeps the VM alive after main returns.
  await lines.cancel();
}

/// Writes the project under [root] and returns how many Dart files it holds.
///
/// Each feature `f<i>` has 12 files in `data/`, `domain/` and `presentation/`
/// and 3 tests. A file imports 1 or 2 `dart:` libraries, a package, its
/// neighbours by relative path, a workspace member, and up to two entities of
/// earlier features by `package:` URI. Every 20th feature holds a cycle.
int _generate(Directory root, int count) {
  final random = Random(303);
  var written = 0;
  void write(String path, String text) {
    File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    if (path.endsWith('.dart')) written++;
  }

  String dart(String className, List<String> directives) {
    const libraries = [
      'dart:async',
      'dart:collection',
      'dart:convert',
      'dart:math'
    ];
    final imports = [
      for (final uri
          in (libraries.toList()..shuffle(random)).take(1 + random.nextInt(2)))
        "import '$uri';",
      ...directives,
    ]..shuffle(random);
    final body = StringBuffer('class $className {\n'
        '  const $className(this.id, this.label);\n\n'
        '  final int id;\n  final String label;\n');
    for (var m = 0; m < 25; m++) {
      body.write('\n  int method$m(int value) {\n'
          '    final shifted = value * ${m + 2} + id;\n'
          "    // A line of logic, so the file is as long as a real one.\n"
          '    return shifted.isEven ? shifted : shifted + label.length;\n'
          '  }\n');
    }
    return '${imports.join('\n')}\n\n/// $className.\n$body}\n';
  }

  const members = ['bench_core', 'bench_data', 'bench_ui'];
  final perMember = max(2, count ~/ 30);
  // Eleven at least: the ten files left unsorted are in f1 to f10.
  final features = max(11, (count - 3 * (perMember + 2) - 2) ~/ 15);

  write('pubspec.yaml', '''
name: bench_app
publish_to: none
environment:
  sdk: ^3.6.0
workspace:
${members.map((m) => '  - packages/$m').join('\n')}
dependencies:
  equatable: ^2.0.0
  flutter: {sdk: flutter}
  http: ^1.0.0
${members.map((m) => '  $m: {path: packages/$m}').join('\n')}
dev_dependencies:
  test: ^1.25.0
''');
  for (final member in members) {
    final prefix = 'packages/$member';
    write('$prefix/pubspec.yaml',
        'name: $member\nresolution: workspace\nenvironment:\n  sdk: ^3.6.0\n');
    for (var k = 0; k < perMember; k++) {
      write(
          '$prefix/lib/src/s_$k.dart',
          dart('${_camel(member)}$k', [
            if (k > 0) "import 's_${k - 1}.dart';",
            if (member != 'bench_core')
              "import 'package:bench_core/bench_core.dart';",
          ]));
    }
    write(
        '$prefix/lib/$member.dart',
        [
          for (var k = 0; k < perMember; k++) "export 'src/s_$k.dart';",
        ].join('\n'));
    write(
        '$prefix/test/${member}_test.dart',
        dart('${_camel(member)}Test', [
          "import 'package:test/test.dart';",
          "import 'package:$member/$member.dart';",
        ]));
  }

  write('lib/main.dart', "import 'app.dart';\n\nvoid main() => App;\n");
  write(
      'lib/app.dart',
      dart('App', [
        for (var i = 0; i < features; i++)
          "import 'package:bench_app/features/f$i/presentation/page_0.dart';",
      ]));
  for (var i = 0; i < features; i++) {
    String earlier() => "import 'package:bench_app/features/"
        "f${random.nextInt(i)}/domain/entity_${random.nextInt(2)}.dart';";
    final cycle = i % 20 == 5;
    final files = <String, List<String>>{
      for (var k = 0; k < 2; k++) ...{
        'data/model_$k': ["import '../domain/entity_$k.dart';"],
        'data/repository_$k': [
          "import 'model_$k.dart';",
          "import 'model_${1 - k}.dart';"
        ],
        'domain/entity_$k': [
          if (k == 1) "import 'entity_0.dart';",
          if (cycle && k == 0) "import '../presentation/page_0.dart';",
        ],
        'domain/use_case_$k': [
          "import 'entity_$k.dart';",
          "import '../data/repository_$k.dart';"
        ],
        'presentation/page_$k': [
          "import 'widget_$k.dart';",
          "import '../domain/use_case_$k.dart';"
        ],
        'presentation/widget_$k': ["import '../domain/entity_$k.dart';"],
      },
    };
    for (final MapEntry(key: name, value: own) in files.entries) {
      final layer = name.split('/').first;
      write(
          'lib/features/f$i/$name.dart',
          dart('F$i${_camel(name.split('/').last)}', [
            ...own,
            switch (layer) {
              'data' => "import 'package:http/http.dart';\n"
                  "import 'package:bench_data/bench_data.dart';",
              'domain' => "import 'package:equatable/equatable.dart';\n"
                  "import 'package:bench_core/bench_core.dart';",
              _ => "import 'package:flutter/material.dart';\n"
                  "import 'package:bench_ui/bench_ui.dart';",
            },
            if (i > 0)
              for (var e = random.nextInt(3); e > 0; e--) earlier(),
          ]));
    }
    for (final name in [
      'domain/entity_0',
      'domain/use_case_0',
      'data/repository_0'
    ]) {
      write(
          'test/features/f$i/${name.split('/').last}_test.dart',
          dart('F${i}Test', [
            "import 'package:test/test.dart';",
            "import 'package:bench_app/features/f$i/$name.dart';",
          ]));
    }
  }
  return written;
}

/// `use_case_0` as `UseCase0`.
String _camel(String name) => name
    .split('_')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
    .join();

ProcessResult _run(String binary, List<String> args, String dir) =>
    Process.runSync(binary, args, workingDirectory: dir);

void _git(String dir, List<String> args) {
  final result = Process.runSync(
      'git',
      [
        '-c',
        'user.name=bench',
        '-c',
        'user.email=bench@invalid',
        '-c',
        'commit.gpgsign=false',
        ...args
      ],
      workingDirectory: dir);
  if (result.exitCode != 0) {
    throw StateError('git ${args.first}: ${result.stderr}');
  }
}

Duration _time(void Function() run) {
  final watch = Stopwatch()..start();
  run();
  return watch.elapsed;
}

Duration _median(Iterable<Duration> times) =>
    (times.toList()..sort())[times.length ~/ 2];

String _ms(Duration d) => '${d.inMilliseconds} ms';
