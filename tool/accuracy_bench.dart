// Dart imports:
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

// Package imports:
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// The public projects measured, each pinned so that anyone gets the same
/// numbers.
const _projects = [
  (
    url: 'https://github.com/Franklyn-R-Silva/tidy_imports',
    commit: 'b46388b7f0251e0dff6160a90f9777dbbcd3b8fb',
  ),
  (
    url: 'https://github.com/rrousselGit/riverpod',
    commit: 'eefce89dd88e164639284cdcfdc0a91223c83fb6',
  ),
  (
    url: 'https://github.com/flutter/samples',
    commit: '6e54d9000b5d39be3e29c4938a248da570579347',
  ),
  (
    url: 'https://github.com/zulip/zulip-flutter',
    commit: 'e822dcfcf15d6ec4b1cc5aa53a0e42aa439cd31f',
  ),
];

/// Measures whether the graph's answers are right (#400), where
/// `tool/mcp_bench.dart` measures how long they take.
///
/// Run: `dart tool/accuracy_bench.dart <binary> <folder> [commits]`
///
/// `<binary>` is `dart compile exe bin/tidy_imports.dart -o <binary>`.
/// `<folder>` gets a clone of each of [_projects], about 700 MB, and keeps it
/// for the next run; Part 2 checks old commits out there. `[commits]` is 200
/// by default.
///
/// **Part 1, import resolution.** Every URI of an `import`, `export` or `part`
/// that names a project file, as package:analyzer parses the directive and
/// `Uri.resolve` resolves it, is looked up in the edges of
/// `--report --format=json`. A miss is printed with its file and line: `NOT
/// LINKED` when the file it names exists, which is a bug here, and `no such
/// file` when it does not, which is `dart analyze`'s `uri_does_not_exist`.
///
/// **Part 2, `--affected` against git history.** For the last `[commits]`
/// commits that change a Dart file under a `lib/` and a `_test.dart` file,
/// `--affected` gets the `lib/` files and should list the tests. Files the
/// commit deletes are left out on both sides. Every missed test is printed
/// with its commit, also one in a package whose `lib/` the commit did not
/// change, where there is nothing to run `--affected` on. Precision is not
/// scored: `--affected` lists every test the imports reach, by design.
///
/// **Part 3, an agent with and without the server**, is run by hand before a
/// release, since it calls a model and costs usage:
///
/// 1. Check riverpod out at its commit above and run `flutter pub get` there,
///    with Flutter's master channel, as its CI does. Give each run its own copy.
///    The tasks, where `<core>` is `packages/riverpod_devtool_core/lib/src`:
///    1. Which tests should run after changing
///       `<core>/search/fuzzy_match.dart`?
///    2. Which files import `packages/riverpod_lint/lib/src/imports.dart`,
///       directly or not?
///    3. Where is `InspectorSettings` declared, and which import line does
///       `packages/riverpod_devtool/lib/src/tree_list.dart` need for it?
///    4. Move `<core>/frames.dart` to `<core>/inspection/` and fix every
///       import.
///    5. Can `examples/marvel/lib/src/result.dart` be deleted, with its
///       generated part, without breaking the build?
///
///    In tasks 1 and 2, ask for every file that reaches it through imports or
///    exports (and parts, in task 2), directly or not: that is what is checked.
///    Except in task 4, ask for the answer after a line `ANSWER:`, to compare
///    it.
/// 2. Write two MCP configs, with the server and without it. With it, also run
///    the binary with `--setup-agent --apply`, for the `AGENTS.md` block, and
///    replace each `dart run tidy_imports` of the block with `<binary>`:
///    riverpod does not depend on tidy_imports, so that command fails there.
///    The sorting hook it writes does nothing there, for the same reason.
///
///    ```json
///    {"mcpServers": {"tidy_imports": {"command": "<binary>", "args": ["--mcp"]}}}
///    {"mcpServers": {}}
///    ```
/// 3. Run each task three times with each config, always the same model.
///    `--setting-sources project` leaves your own settings and hooks out, and
///    `SHELL=/bin/bash` the aliases of your shell. Allow the same tools on both
///    sides, all of Bash in a sandbox: a list of commands denies the scripts the
///    side without the server writes, and each denial costs it a turn. In
///    `<sandbox>`, `sandbox.enabled` is true and `allowUnsandboxedCommands`
///    false; `filesystem` has in `allowWrite` `/tmp` and the folders `dart`
///    writes to (`~/.dartServer`, `~/.dart-tool`, `~/.config/dart` and
///    `~/.pub-cache`), and in `denyRead` the right answers and earlier runs.
///
///    ```sh
///    SHELL=/bin/bash claude -p "<task>" --model <model> \
///      --setting-sources project --settings <sandbox> \
///      --strict-mcp-config --mcp-config <config> \
///      --allowedTools Read,Grep,Glob,Edit,Write,Bash,mcp__tidy_imports \
///      --output-format stream-json --verbose > run.jsonl
///    ```
/// 4. From `run.jsonl`, count the `tool_use` blocks of the `assistant`
///    messages, and take `modelUsage`, `total_cost_usd` and `duration_ms` from
///    the last line, `result`. Input tokens are the ones read, and both cache
///    counts.
/// 5. Check the answer: tasks 1 and 2 against a second walk of the imports,
///    one that does not use tidy_imports; task 3 against the declaration and the
///    library that exports it; task 4 by the file at its new path and
///    `dart analyze` with no error that was not there before; task 5 is "yes"
///    when nothing imports the file and `dart analyze` passes without it.
/// 6. Report the median of the three runs, the right answers out of three, the
///    model, `claude --version` and the date in `docs/architecture.md`.
Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3) {
    stderr.writeln(
        'Usage: dart tool/accuracy_bench.dart <binary> <folder> [commits]');
    exit(64);
  }
  final binary = File(args[0]).absolute.path;
  final folder =
      (Directory(args[1]).absolute..createSync(recursive: true)).path;
  final commits = args.length > 2 ? int.parse(args[2]) : 200;

  // The projects share nothing, so each has its isolate.
  final results = await Future.wait([
    for (final (:url, :commit) in _projects)
      Isolate.run(() => _measure(binary, folder, url, commit, commits)),
  ]);
  for (final (:log, resolution: _, affected: _) in results) {
    stdout.write(log);
  }
  stdout
    ..writeln('\n| Project | Files read | Directives | Linked | No such file '
        '| Not linked |')
    ..writeln('|---|--:|--:|--:|--:|--:|')
    ..writeln([for (final r in results) r.resolution].join('\n'))
    ..writeln('\n| Project | Commits | Tests changed | Listed | Recall '
        '| Commits with every test listed |')
    ..writeln('|---|--:|--:|--:|--:|--:|')
    ..writeln([for (final r in results) r.affected].join('\n'));
}

/// Both parts on the project at [url]: the misses, and each table's row.
({String log, String resolution, String affected}) _measure(
    String binary, String folder, String url, String commit, int commits) {
  final name = url.split('/').last;
  final dir = '$folder/${name}_bench';
  if (!Directory(dir).existsSync()) {
    _git(folder, ['clone', '-q', '--no-checkout', url, dir]);
  }
  _git(dir, ['checkout', '-q', '--detach', commit]);
  final log = StringBuffer('\n# $name at ${commit.substring(0, 10)}\n');
  final resolution = '| $name ${_resolution(binary, dir, log)}';
  final affected = '| $name ${_affected(binary, dir, commit, commits, log)}';
  return (log: '$log', resolution: resolution, affected: affected);
}

/// Part 1 on the project in [dir]: logs the misses, returns the table's row.
String _resolution(String binary, String dir, StringBuffer misses) {
  final report = _run(binary, ['--report'], dir);
  if (report['errors'] case [final first, ...]) {
    throw StateError('--report in $dir: $first');
  }
  final edges = {
    for (final file in report['files'] as List)
      (file as Map)['path'] as String: (file['imports'] as List).toSet(),
  };
  // Package name -> its folders, '' or 'packages/core/'.
  final packages = <String, List<String>>{};
  for (final path in _git(dir, ['ls-files', '*pubspec.yaml']).split('\n')) {
    if (path.split('/').last != 'pubspec.yaml') continue;
    final name = RegExp(r'''^name:\s*["']?(\w+)''', multiLine: true)
        .firstMatch(File('$dir/$path').readAsStringSync())
        ?.group(1);
    if (name == null) continue;
    (packages[name] ??= [])
        .add(path.substring(0, path.length - 'pubspec.yaml'.length));
  }

  var linked = 0;
  var absent = 0;
  var missed = 0;
  for (final MapEntry(key: file, value: imports) in edges.entries) {
    final parsed = parseString(
        content: utf8.decode(File('$dir/$file').readAsBytesSync(),
            allowMalformed: true),
        throwIfDiagnostics: false);
    for (final directive
        in parsed.unit.directives.whereType<UriBasedDirective>()) {
      for (final literal in [
        directive.uri,
        if (directive is NamespaceDirective)
          for (final configuration in directive.configurations)
            configuration.uri,
      ]) {
        final uri = literal.stringValue;
        final targets = uri == null
            ? const <String>[]
            : _targets(uri, file: file, packages: packages);
        // A file that names itself is no edge.
        if (targets.isEmpty || targets.contains(file)) continue;
        if (targets.any(imports.contains)) {
          linked++;
          continue;
        }
        final exists = targets.any((path) => File('$dir/$path').existsSync());
        exists ? missed++ : absent++;
        final line = parsed.lineInfo.getLocation(literal.offset).lineNumber;
        misses.writeln('${exists ? 'NOT LINKED' : 'no such file'}: '
            '$file:$line $uri');
      }
    }
  }
  return '| ${edges.length} | ${linked + absent + missed} | $linked '
      '| $absent | $missed |';
}

/// The project files [uri], written in [file], may name: none for `dart:` or
/// a package outside the project, and several only for a package name that
/// several folders have and none of them holds [file].
///
/// Not `resolveUri`, which is what is measured.
List<String> _targets(String uri,
    {required String file, required Map<String, List<String>> packages}) {
  // A file under a lib/ is itself a package: URI, so `..` stops at lib/.
  String? base;
  var depth = -1;
  packages.forEach((name, dirs) {
    for (final dir in dirs) {
      if (file.startsWith('${dir}lib/') && dir.length > depth) {
        base = 'package:$name/${file.substring(dir.length + 4)}';
        depth = dir.length;
      }
    }
  });
  final resolved = Uri.parse(base ?? 'file:///$file').resolve(uri);
  if (resolved.scheme == 'file') {
    return [Uri.decodeComponent(resolved.path.substring(1))];
  }
  if (resolved.scheme != 'package') return const [];
  final name = resolved.pathSegments.first;
  final rest = resolved.pathSegments.skip(1).join('/');
  final dirs = packages[name] ?? const [];
  final around = dirs.where(file.startsWith).toList()
    ..sort((a, b) => b.length - a.length);
  return [
    for (final dir in around.isEmpty ? dirs : around.take(1)) '${dir}lib/$rest'
  ];
}

/// Part 2 on the clone in [dir], back from [commit]: logs the missed tests,
/// returns the table's row.
String _affected(
    String binary, String dir, String commit, int limit, StringBuffer misses) {
  final log = _git(dir, [
    'log', '--no-merges', '--no-renames', '--diff-filter=d', '--name-only', //
    '--format=%x00%H', commit, '--', '*.dart',
  ]);
  var commits = 0;
  var total = 0;
  var listed = 0;
  var whole = 0;
  for (final entry in log.split('\x00').skip(1)) {
    if (commits == limit) break;
    final [sha, ...paths] = const LineSplitter().convert(entry.trim());
    bool under(String path, List<String> names) =>
        (path.split('/')..removeLast()).any(names.contains);
    const tests = ['test', 'integration_test'];
    final lib =
        paths.where((p) => under(p, ['lib']) && !under(p, tests)).toList();
    final truth = paths
        .where((p) => p.endsWith('_test.dart') && under(p, tests))
        .toList();
    if (lib.isEmpty || truth.isEmpty) continue;
    _git(dir, ['checkout', '-q', '--detach', sha]);
    // The folder to run in: the clone's, or, at a commit where it holds
    // packages but no pubspec.yaml of its own, each package's.
    String? root(String path) {
      final folders = path.split('/')..removeLast();
      for (var i = 0; i <= folders.length; i++) {
        final prefix = folders.take(i).map((f) => '$f/').join();
        if (File('$dir/${prefix}pubspec.yaml').existsSync()) return prefix;
      }
      return null;
    }

    final short = sha.substring(0, 10);
    final roots = lib.map(root).toSet();
    final found = <String>{};
    for (final at in roots.nonNulls) {
      if (!truth.any((path) => root(path) == at)) continue;
      final changed = lib.where((path) => root(path) == at);
      final document = _run(
          binary,
          ['--affected', '--', ...changed.map((p) => p.substring(at.length))],
          '$dir/$at');
      if (document['errors'] case [final first, ...]) {
        throw StateError('--affected at $short in $dir/$at: $first');
      }
      for (final test in document['affected'] as List) {
        found.add('$at${(test as Map)['path']}');
      }
    }
    final missed = truth.where((test) => !found.contains(test)).toList();
    for (final test in missed) {
      misses.writeln('missed: $short $test'
          '${roots.contains(root(test)) ? '' : ' (no lib/ change in its package)'}');
    }
    commits++;
    total += truth.length;
    listed += truth.length - missed.length;
    if (missed.isEmpty) whole++;
  }
  final recall =
      total == 0 ? '-' : '${(100 * listed / total).toStringAsFixed(1)}%';
  return '| $commits | $total | $listed | $recall | $whole |';
}

/// The document of `--format=json` [args]: its `errors` say what went wrong.
Map<String, Object?> _run(String binary, List<String> args, String dir) {
  final result = Process.runSync(binary, ['--format=json', ...args],
      workingDirectory: dir, stdoutEncoding: utf8, stderrEncoding: utf8);
  try {
    return jsonDecode(result.stdout as String) as Map<String, Object?>;
  } on FormatException {
    throw StateError('${args.first} in $dir gave no JSON: ${result.stderr}');
  }
}

String _git(String dir, List<String> args) {
  final result = Process.runSync('git', ['-c', 'core.quotePath=false', ...args],
      workingDirectory: dir, stdoutEncoding: utf8, stderrEncoding: utf8);
  if (result.exitCode != 0) {
    throw StateError('git ${args.first} in $dir: ${result.stderr}');
  }
  return result.stdout as String;
}
