/// The project's own import graph, built from the directives the sorter
/// already reads on every run.
///
/// Nodes are project files, named by their path from the project root with
/// `/` separators (`lib/src/foo.dart`). Edges point from a file to the project
/// files it depends on — `import`, `export` and `part` all count, since all
/// three create a reason for a file to exist.
///
/// `dart:` URIs and packages outside the project are not nodes: nothing here
/// can say anything useful about them.
class ImportGraph {
  /// File -> the project files it depends on.
  ///
  /// [ImportGraph.build] guarantees every target is also a key. A graph made
  /// by hand need not: a target that is not a key is treated as a leaf.
  final Map<String, Set<String>> edges;

  /// Package directory -> package name, for every package the graph spans.
  /// The root package lives at `''`.
  final Map<String, String> packages;

  const ImportGraph(this.edges, {this.packages = const {'': ''}});

  /// Builds a graph from [directivesByFile], a map of project-relative file
  /// path to the raw URIs that file declares.
  ///
  /// [packageName] resolves `package:<packageName>/x.dart` to `lib/x.dart`.
  /// [packages] does the same for sub-packages of a monorepo: a directory
  /// (`packages/core`) mapped to the name its own pubspec declares, so
  /// `package:core/x.dart` resolves to `packages/core/lib/x.dart`.
  ///
  /// A URI that does not resolve to a file in [directivesByFile] is dropped:
  /// it points outside the project, or at something that is not there.
  factory ImportGraph.build(
    Map<String, List<String>> directivesByFile,
    String packageName, {
    Map<String, String> packages = const {},
  }) {
    final files = directivesByFile.keys.toSet();
    final edges = <String, Set<String>>{};

    for (final entry in directivesByFile.entries) {
      final from = entry.key;
      final targets = <String>{};
      for (final uri in entry.value) {
        final resolved = resolveUri(
          uri,
          from: from,
          packageName: packageName,
          packages: packages,
        );
        // A self-edge is a file parting or importing itself: not a dependency,
        // and it would show up as a one-file cycle.
        if (resolved != null && resolved != from && files.contains(resolved)) {
          targets.add(resolved);
        }
      }
      edges[from] = targets;
    }
    return ImportGraph(edges, packages: {'': packageName, ...packages});
  }

  /// Every group of files that depend on each other, directly or through
  /// others — the strongly connected components with more than one member.
  /// Each group is sorted; groups come largest first.
  ///
  /// A group is the right unit for "these files cannot be separated", but it
  /// is not itself a path: see [cycleWalk] for arrows that follow real edges.
  ///
  /// Dart allows import cycles, so nothing in the toolchain surfaces them —
  /// but two files in one cannot be understood, tested or moved apart.
  List<List<String>> cycles() {
    final found = _stronglyConnected().where((c) => c.length > 1).toList()
      ..forEach((c) => c.sort())
      ..sort((a, b) {
        final bySize = b.length.compareTo(a.length);
        return bySize != 0 ? bySize : a.first.compareTo(b.first);
      });
    return found;
  }

  /// A shortest closed walk through [group] starting at its first member,
  /// following only edges that exist. The last element points back to the
  /// first.
  ///
  /// Sorting a group alphabetically and drawing arrows between neighbours
  /// used to claim imports that no file declares; a developer following those
  /// arrows to decide which import to cut opened the wrong file. In a group of
  /// two or more, a walk back to any member always exists.
  List<String> cycleWalk(List<String> group) {
    if (group.isEmpty) return const [];
    final members = group.toSet();
    final start = group.first;

    final parent = <String, String>{};
    final queue = <String>[start];
    var head = 0;
    while (head < queue.length) {
      final node = queue[head++];
      final targets = (edges[node] ?? const <String>{}).toList()..sort();
      for (final next in targets) {
        if (!members.contains(next)) continue;
        if (next == start) {
          final walk = <String>[];
          for (String? at = node; at != null; at = parent[at]) {
            walk.add(at);
          }
          return walk.reversed.toList();
        }
        if (parent.containsKey(next)) continue;
        parent[next] = node;
        queue.add(next);
      }
    }
    return [start];
  }

  /// Library files that no entry point can reach.
  ///
  /// Walks [edges] from every file in [roots] and from every file outside a
  /// `lib/` — tests, tools, examples are entry points by nature — and reports
  /// the library files never visited. It sees through a dead barrel to the
  /// files it exports, and through a pair of dead files that import each
  /// other. It is only as good as [roots]: an entry point
  /// the caller failed to name is reported along with everything only it
  /// reaches.
  List<String> unreachable({required Set<String> roots}) {
    final visited = reachable([
      ...roots.where(edges.containsKey),
      ...edges.keys.where((f) => !isLibraryFile(f)),
    ]);
    return edges.keys
        .where((file) => isLibraryFile(file) && !visited.contains(file))
        .toList()
      ..sort();
  }

  /// Every file a walk along [edges] from the files in [from] gets to, at any
  /// depth, those files included.
  Set<String> reachable(Iterable<String> from) {
    final queue = [...from];
    final visited = queue.toSet();
    var head = 0;
    while (head < queue.length) {
      for (final next in edges[queue[head++]] ?? const <String>{}) {
        if (visited.add(next)) queue.add(next);
      }
    }
    return visited;
  }

  /// How many project files depend on each file — its fan-in. Every node is
  /// a key, so a file nothing imports reads 0.
  Map<String, int> fanIn() {
    final counts = {for (final file in edges.keys) file: 0};
    for (final targets in edges.values) {
      for (final target in targets) {
        counts[target] = (counts[target] ?? 0) + 1;
      }
    }
    return counts;
  }

  /// How many project files each file depends on — its fan-out.
  Map<String, int> fanOut() =>
      {for (final entry in edges.entries) entry.key: entry.value.length};

  /// The feature [file] belongs to: its directory under `lib/`, cut to
  /// [depth] folders — or null for a file outside every `lib/`.
  ///
  /// `lib/src/` is pub's convention for "private", not a feature, so it is
  /// looked through: at depth 1 both `lib/auth/x.dart` and
  /// `lib/src/auth/x.dart` fall in their `auth` folder. A file directly in
  /// `lib/` (or `lib/src/`) belongs to that directory. The name is the real
  /// path prefix, so a reader can find it.
  String? featureOf(String file, int depth) {
    final root = libraryRoot(file, packages);
    if (root == null) return null;
    final dirs = file.substring(root.length).split('/')..removeLast();
    final skip = dirs.isNotEmpty && dirs.first == 'src' ? 1 : 0;
    final kept = dirs.take(skip + (depth < 0 ? 0 : depth));
    return [root.substring(0, root.length - 1), ...kept].join('/');
  }

  /// Every feature at [depth], with its size and how it couples to the rest,
  /// sorted by name. Only files under a `lib/` take part, and only edges that
  /// cross from one feature into another count.
  List<FeatureMetrics> features(int depth) {
    final files = <String, int>{};
    final afferent = <String, int>{};
    final efferent = <String, int>{};
    for (final entry in edges.entries) {
      final from = featureOf(entry.key, depth);
      if (from == null) continue;
      files[from] = (files[from] ?? 0) + 1;
      for (final target in entry.value) {
        final to = featureOf(target, depth);
        if (to == null || to == from) continue;
        efferent[from] = (efferent[from] ?? 0) + 1;
        afferent[to] = (afferent[to] ?? 0) + 1;
      }
    }
    return [
      for (final name in files.keys.toList()..sort())
        FeatureMetrics(
          name,
          files: files[name]!,
          afferent: afferent[name] ?? 0,
          efferent: efferent[name] ?? 0,
        ),
    ];
  }

  /// Every pair of features at [depth] joined by at least one edge, with the
  /// number of imports from one into the other — heaviest first.
  List<Coupling> coupling(int depth) {
    final counts = <String, Map<String, int>>{};
    for (final entry in edges.entries) {
      final from = featureOf(entry.key, depth);
      if (from == null) continue;
      for (final target in entry.value) {
        final to = featureOf(target, depth);
        if (to == null || to == from) continue;
        final row = counts.putIfAbsent(from, () => {});
        row[to] = (row[to] ?? 0) + 1;
      }
    }
    return [
      for (final from in counts.entries)
        for (final to in from.value.entries)
          Coupling(from.key, to.key, to.value),
    ]..sort((a, b) {
        final byEdges = b.edges.compareTo(a.edges);
        if (byEdges != 0) return byEdges;
        final byFrom = a.from.compareTo(b.from);
        return byFrom != 0 ? byFrom : a.to.compareTo(b.to);
      });
  }

  /// Every edge one of [rules] forbids, once each, in path order: the
  /// importer's path matches the rule's first pattern and the target's path
  /// its second. Paths are read with a leading slash (`/lib/a.dart`), as
  /// `ignored_files` reads them, so a `forbidden_imports` rule is written the
  /// same way. `ForbiddenImport.compile` makes a rule.
  List<(String, String)> forbidden(List<(RegExp, RegExp)> rules) => [
        for (final from in edges.keys.toList()..sort())
          for (final to in edges[from]!.toList()..sort())
            if (rules.any((rule) => rule.forbids(from, to))) (from, to),
      ];

  /// The reverse of [edges]: each file something imports, mapped to the
  /// files that import it. A file nothing imports is not a key. Built on each
  /// call.
  Map<String, Set<String>> get importers {
    final importers = <String, Set<String>>{};
    edges.forEach((from, targets) {
      for (final to in targets) {
        (importers[to] ??= {}).add(from);
      }
    });
    return importers;
  }

  /// Whether [file] sits under the `lib/` of any package in [packages].
  bool isLibraryFile(String file) => libraryRoot(file, packages) != null;

  /// Tarjan's strongly connected components, iterative so a deep project
  /// cannot overflow the stack.
  List<List<String>> _stronglyConnected() {
    final index = <String, int>{};
    final low = <String, int>{};
    final onStack = <String>{};
    final stack = <String>[];
    final components = <List<String>>[];
    var counter = 0;

    // Each node's children are snapshotted once, when its frame is pushed.
    // Re-sorting them on every visit made a hub file with d imports cost
    // d² log d, and the order does not change the partition anyway.
    _Frame push(String node) {
      index[node] = low[node] = counter++;
      stack.add(node);
      onStack.add(node);
      return _Frame(node, (edges[node] ?? const <String>{}).toList()..sort());
    }

    for (final root in edges.keys) {
      if (index.containsKey(root)) continue;
      final work = <_Frame>[push(root)];

      while (work.isNotEmpty) {
        final frame = work.last;
        final node = frame.node;

        if (frame.next < frame.targets.length) {
          final child = frame.targets[frame.next++];
          if (!index.containsKey(child)) {
            work.add(push(child));
          } else if (onStack.contains(child)) {
            low[node] = _min(low[node]!, index[child]!);
          }
          continue;
        }

        work.removeLast();
        if (work.isNotEmpty) {
          final parent = work.last.node;
          low[parent] = _min(low[parent]!, low[node]!);
        }

        if (low[node] == index[node]) {
          final component = <String>[];
          String popped;
          do {
            popped = stack.removeLast();
            onStack.remove(popped);
            component.add(popped);
          } while (popped != node);
          components.add(component);
        }
      }
    }
    return components;
  }
}

/// One feature of the project and how it is coupled to the others.
///
/// [afferent] counts the imports reaching in from other features, [efferent]
/// the imports going out to them — Robert C. Martin's Ca and Ce.
class FeatureMetrics {
  final String name;
  final int files;
  final int afferent;
  final int efferent;

  const FeatureMetrics(
    this.name, {
    required this.files,
    required this.afferent,
    required this.efferent,
  });

  /// Ce / (Ca + Ce): 0 for a feature everything leans on and that leans on
  /// nothing, 1 for one that only leans on others. Null when it has no edge
  /// to any other feature at all.
  double? get instability {
    final total = afferent + efferent;
    return total == 0 ? null : efferent / total;
  }
}

/// [edges] imports from files of feature [from] into files of feature [to].
class Coupling {
  final String from;
  final String to;
  final int edges;

  const Coupling(this.from, this.to, this.edges);
}

/// The cheapest place to cut an import cycle between features: the
/// [directives] of feature [from] that import feature [to], against [back]
/// the other way. [partial] when the cycle goes through other features too, so
/// it can remain after the cut. What `cheapestCut` finds.
typedef ImportCut = ({
  String from,
  String to,
  List<({String path, int line})> directives,
  int back,
  bool partial,
});

/// Of the features at [featureDepth] that the import cycle [group] crosses,
/// the direction from one to another with the fewest directives (#307); null
/// when the group stays inside one feature. A tie goes to a direction that does
/// not lead from a folder into one below it, then to the first by name.
///
/// Only a directive between two files of [group] counts: any other is in no
/// cycle. [directivesOf] gives a file's directives, each with its line and
/// its URIs, as `directiveSources` reads them. A direction with a directive in
/// one of [generated] is no cut, since its generator writes it back; null when
/// every direction has one.
ImportCut? cheapestCut(
  ImportGraph graph,
  List<String> group, {
  required int featureDepth,
  required List<({int line, String source, List<String> uris})> Function(
          String path)
      directivesOf,
  Set<String> generated = const {},
}) {
  final featureOf = {
    for (final file in group) file: graph.featureOf(file, featureDepth),
  };
  // Inside one feature: no file need be read.
  if (featureOf.values.nonNulls.toSet().length < 2) return null;

  final directions = <(String, String), List<({String path, int line})>>{};
  for (final path in group) {
    final from = featureOf[path];
    if (from == null) continue;
    for (final (:line, source: _, :uris) in directivesOf(path)) {
      // A set: a conditional import is one directive, whatever it names.
      final targets = {
        for (final uri in uris)
          featureOf[resolveUri(uri,
              from: path,
              packageName: graph.packages['']!,
              packages: graph.packages)],
      };
      for (final to in targets.nonNulls) {
        if (to == from) continue;
        (directions[(from, to)] ??= []).add((path: path, line: line));
      }
    }
  }
  final byHand = directions.entries
      .where((entry) => !entry.value.any((d) => generated.contains(d.path)));
  if (byHand.isEmpty) return null;

  // `lib` into `lib/src` is a package's public export, or an app's `main.dart`
  // opening its home: the import back up is the one to cut.
  int down((String, String) way) => way.$2.startsWith('${way.$1}/') ? 1 : 0;
  final fewest = byHand.reduce((a, b) {
    var order = a.value.length.compareTo(b.value.length);
    if (order == 0) order = down(a.key).compareTo(down(b.key));
    if (order == 0) order = a.key.$1.compareTo(b.key.$1);
    if (order == 0) order = a.key.$2.compareTo(b.key.$2);
    return order <= 0 ? a : b;
  });
  final (from, to) = fewest.key;
  return (
    from: from,
    to: to,
    directives: fewest.value,
    back: directions[(to, from)]?.length ?? 0,
    partial: featureOf.values.toSet().length > 2,
  );
}

/// One node on Tarjan's explicit stack: the node, its children in a fixed
/// order, and how many of them have been walked.
class _Frame {
  final String node;
  final List<String> targets;
  int next = 0;

  _Frame(this.node, this.targets);
}

int _min(int a, int b) => a < b ? a : b;

/// The project file [uri] points at, or null when it points outside.
///
/// Three forms name a project file: a `package:` URI of the root package or
/// of one of [packages], a path relative to [from], and a root-relative one.
/// All go through the same segment walk, so `.`, `..` and empty segments mean
/// the same thing in each; a URI climbing above the project is null. A
/// relative or root-relative URI in a file under a `lib/` never climbs out of
/// that `lib/`.
///
/// Root-relative means a leading `/`, which Dart resolves against the `lib/`
/// of the importing file's own package — `export '/features/x.dart'` from
/// `lib/index.dart` is `package:<self>/features/x.dart`. FlutterFlow writes
/// its barrels this way, so dropping the form made every file such a barrel
/// exported look unreachable.
String? resolveUri(
  String uri, {
  required String from,
  required String packageName,
  Map<String, String> packages = const {},
}) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('http:') || uri.startsWith('https:')) return null;
  // Dart decodes `%20` and the like before it looks for the file (#344).
  try {
    uri = Uri.decodeFull(uri);
  } on ArgumentError {
    // A `%` without two hex digits: read as written.
  } on FormatException {
    // Escapes that are not UTF-8: read as written.
  }

  final List<String> base;
  final String rest;
  var floor = 0;
  if (uri.startsWith('/')) {
    final root = libraryRoot(from, packages);
    // Outside a lib/ there is no package root to be relative to.
    if (root == null) return null;
    base = root.split('/')..removeLast();
    rest = uri.substring(1);
    // `..` stops at the package here too: `/../b.dart` is lib/b.dart (#342).
    floor = base.length;
  } else if (uri.startsWith('package:')) {
    final slash = uri.indexOf('/');
    if (slash < 0) return null;
    final name = uri.substring('package:'.length, slash);
    rest = uri.substring(slash + 1);
    // Two packages may share a name — two `example` apps, say, or a test
    // fixture and the root (#199). The innermost one the importing file lives
    // in is the one it means, a fixture inside a package named like it too
    // (#211); taking another drew an edge no file declares. From outside
    // every one, the root's name is the root's.
    String? holder;
    String? other;
    for (final entry in packages.entries) {
      if (entry.value != name || entry.key.isEmpty) continue;
      if (from.startsWith('${entry.key}/')) {
        if (holder == null || entry.key.length > holder.length) {
          holder = entry.key;
        }
      } else if (name != packageName) {
        other ??= entry.key;
      }
    }
    final dir = holder ?? other;
    if (dir == null && name != packageName) return null;
    base = [...?dir?.split('/'), 'lib'];
  } else {
    base = from.split('/')..removeLast();
    rest = uri;
    // Dart resolves it against the file's `package:` URI, where `..` stops at
    // the package: `../../b.dart` from lib/src/a.dart is lib/b.dart (#342).
    floor = (libraryRoot(from, packages)?.split('/').length ?? 1) - 1;
  }

  final parts = [...base];
  for (final segment in rest.split('/')) {
    if (segment == '.' || segment.isEmpty) continue;
    if (segment == '..') {
      if (parts.isEmpty) return null;
      if (parts.length > floor) parts.removeLast();
      continue;
    }
    parts.add(segment);
  }
  return parts.isEmpty ? null : parts.join('/');
}

/// The `lib/` directory [file] belongs to, as a prefix (`lib/`,
/// `packages/core/lib/`), or null for a file outside every one. [packages]
/// maps each package directory to its name; the root's `lib/` always counts.
String? libraryRoot(String file, Map<String, String> packages) {
  String? best;
  for (final dir in [...packages.keys, '']) {
    final prefix = dir.isEmpty ? 'lib/' : '$dir/lib/';
    if (file.startsWith(prefix) &&
        (best == null || prefix.length > best.length)) {
      best = prefix;
    }
  }
  return best;
}

/// Every file up to [steps] edges of [graph] from [start] along [next] (null:
/// to the end), [start] left out, with its distance and the file one step
/// nearer, the first by path when several are. The nearest first, then those
/// in [start]'s feature at [featureDepth], when given, then by path (#402).
Map<String, ({int distance, String via})> nearestFirst(
  ImportGraph graph,
  String start,
  Iterable<String>? Function(String file) next, {
  int? steps,
  int? featureDepth,
}) {
  final feature =
      featureDepth == null ? null : graph.featureOf(start, featureDepth);
  bool near(String file) =>
      feature != null && graph.featureOf(file, featureDepth!) == feature;
  final found = <String, ({int distance, String via})>{};
  var frontier = [start];
  for (var step = 1;
      frontier.isNotEmpty && (steps == null || step <= steps);
      step++) {
    final via = <String, String>{};
    for (final file in frontier) {
      for (final other in next(file) ?? const <String>[]) {
        if (other == start || found.containsKey(other)) continue;
        via.putIfAbsent(other, () => file);
      }
    }
    frontier = via.keys.toList()..sort();
    for (final file in [
      ...frontier.where(near),
      ...frontier.where((file) => !near(file)),
    ]) {
      found[file] = (distance: step, via: via[file]!);
    }
  }
  return found;
}

/// A compiled `forbidden_imports` rule, as `ForbiddenImport.compile` returns
/// it: the importer's pattern and the target's.
extension ForbiddenRule on (RegExp, RegExp) {
  /// Whether the rule forbids [from] to import [to], both read with a leading
  /// slash (`/lib/a.dart`), as `ignored_files` reads a path.
  bool forbids(String from, String to) =>
      $1.hasMatch('/$from') && $2.hasMatch('/$to');
}
