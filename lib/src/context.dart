// Project imports:
import 'package:tidy_imports/src/graph.dart';

/// How far `--context` looks in the history of a file (#401): its last
/// [historyCommits] commits, those that change more than [bulkFiles] files
/// (a format run, a rename sweep) left out. A file changed with it when both
/// are in [minTogether] of them or more, and in [minTogetherPercent] % of
/// them or more.
const historyCommits = 200;
const bulkFiles = 50;
const minTogether = 2;
const minTogetherPercent = 30;

/// The files imports tie to [path], in the order `--context` lists them
/// (#311): what it imports, what imports it, the tests that reach it, then
/// the imports and importers two steps out. The importers in the feature of
/// [path] at [featureDepth] come first, and the closest tests. Each file
/// comes once, the first time it has a place, with how many steps away it is.
List<({String path, String reason, int depth})> importContext(
  ImportGraph graph,
  String path, {
  required bool Function(String file) isTest,
  required int featureDepth,
}) {
  final users = graph.importers;
  final imports =
      nearestFirst(graph, path, (file) => graph.edges[file], steps: 2);
  final importers = nearestFirst(graph, path, (file) => users[file],
      featureDepth: featureDepth);

  final listed = <String, ({String path, String reason, int depth})>{};
  void list(String reason, Map<String, ({int distance, String via})> found,
      bool Function(String file, int depth) where) {
    found.forEach((file, reach) {
      if (!where(file, reach.distance)) return;
      listed.putIfAbsent(
          file, () => (path: file, reason: reason, depth: reach.distance));
    });
  }

  void neighbours(int steps) {
    list('imports', imports, (_, depth) => depth == steps);
    list('imported by', importers,
        (file, depth) => depth == steps && !isTest(file));
  }

  neighbours(1);
  list('test', importers, (file, _) => isTest(file));
  neighbours(2);
  return listed.values.toList();
}

/// The files that changed with [path] in the commits of [log], the most often
/// first, each with in how many of the [commits] it did (#401). [skipped]
/// counts the commits left out for changing more than [bulkFiles] files.
///
/// [log] is what `git log -z --name-only --format=%x00` prints: an empty
/// entry before each commit's names, which are from the top of the
/// repository. [prefix] is the project's folder there, with its `/`, or
/// empty: a name outside it counts toward the size of its commit only, and
/// the others are cut to start at the project.
({int commits, int skipped, List<({String path, int together})> files})
    changedWith(String log, String path, {String prefix = ''}) {
  final together = <String, int>{};
  var commits = 0;
  var skipped = 0;
  var names = <String>[];
  for (final entry in log.split('\x00')) {
    if (entry.isNotEmpty) {
      // git puts a line break between a commit and its first name.
      names.add(
          names.isEmpty && entry.startsWith('\n') ? entry.substring(1) : entry);
      continue;
    }
    if (names.isEmpty) continue;
    if (names.length > bulkFiles) {
      skipped++;
    } else {
      commits++;
      for (final name in names) {
        if (!name.startsWith(prefix)) continue;
        final file = name.substring(prefix.length);
        if (file != path) together[file] = (together[file] ?? 0) + 1;
      }
    }
    names = [];
  }
  return (
    commits: commits,
    skipped: skipped,
    files: [
      for (final MapEntry(key: file, value: count) in together.entries)
        if (count >= minTogether && count * 100 >= commits * minTogetherPercent)
          (path: file, together: count),
    ]..sort((a, b) => a.together != b.together
        ? b.together.compareTo(a.together)
        : a.path.compareTo(b.path)),
  );
}
