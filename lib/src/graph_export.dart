// Project imports:
import 'package:tidy_imports/src/graph.dart';
import 'package:tidy_imports/src/version.dart' show packageVersion;

/// Version of the document [reportJson] builds, and of the JSON document every
/// CLI mode writes, which `--report`'s keys go into. Bumped only when a field
/// changes meaning or goes away; a new field is not a new version.
const reportSchemaVersion = 1;

/// Mermaid's default `maxEdges`: past it, GitHub renders an error box instead
/// of a diagram.
const mermaidEdgeLimit = 500;

/// Mermaid's default `maxTextSize`, in characters: past it, GitHub shows
/// "Maximum text size in diagram exceeded" instead of a diagram (#348).
const mermaidTextLimit = 50000;

/// [graph] as a Mermaid flowchart — the form GitHub draws inline in a README,
/// an issue or a pull request.
///
/// Only [nodes] are drawn, and only the edges between two of them. Files are
/// boxed by the feature [ImportGraph.featureOf] puts them in at
/// [featureDepth]; an edge inside an import cycle or in [forbidden] is red,
/// and a file in [unreachable] is dashed. Ids are `n0…` in path order, so the
/// same graph always prints the same text and a diff of two reports means
/// something.
///
/// [cycles] is what [ImportGraph.cycles] returns; pass it when it is already
/// at hand, or it is worked out again.
String toMermaid(
  ImportGraph graph, {
  required Iterable<String> nodes,
  Set<String> unreachable = const {},
  int featureDepth = 1,
  List<List<String>>? cycles,
  Set<(String, String)> forbidden = const {},
}) {
  final layout = _Layout(graph, nodes, featureDepth, cycles ?? graph.cycles());
  final out = StringBuffer('flowchart LR\n');

  var cluster = 0;
  for (final feature in layout.features.entries) {
    final name = feature.key;
    if (name == null) {
      for (final file in feature.value) {
        out.writeln('  ${layout.id[file]}["${_mermaid(file)}"]');
      }
      continue;
    }
    out.writeln('  subgraph f${cluster++}["${_mermaid(name)}"]');
    for (final file in feature.value) {
      out.writeln(
        '    ${layout.id[file]}["${_mermaid(layout.label(file, name))}"]',
      );
    }
    out.writeln('  end');
  }

  final red = <int>[];
  for (final (index, edge) in layout.edges.indexed) {
    out.writeln('  ${layout.id[edge.$1]} --> ${layout.id[edge.$2]}');
    if (layout.inCycle(edge) || forbidden.contains(edge)) red.add(index);
  }

  if (red.isNotEmpty) {
    out.writeln('  linkStyle ${red.join(',')} stroke:#d33,stroke-width:2px');
  }
  final dead = layout.files.where(unreachable.contains).toList();
  if (dead.isNotEmpty) {
    out
      ..writeln('  classDef dead stroke-dasharray:4 4,color:#888')
      ..writeln('  class ${dead.map((f) => layout.id[f]).join(',')} dead');
  }
  return out.toString();
}

/// How many edges [toMermaid] would draw for the same [nodes] — for warning
/// before a diagram crosses [mermaidEdgeLimit].
int drawnEdges(ImportGraph graph, Iterable<String> nodes) =>
    _Layout(graph, nodes, 1, const []).edges.length;

/// [graph] in Graphviz DOT, for `dot -Tsvg`: the same drawing as [toMermaid],
/// without a size limit, with features as clusters.
String toDot(
  ImportGraph graph, {
  required Iterable<String> nodes,
  Set<String> unreachable = const {},
  int featureDepth = 1,
  List<List<String>>? cycles,
  Set<(String, String)> forbidden = const {},
}) {
  final layout = _Layout(graph, nodes, featureDepth, cycles ?? graph.cycles());
  final out = StringBuffer()
    ..writeln('digraph imports {')
    ..writeln('  rankdir=LR;')
    ..writeln('  node [shape=box, style=rounded, fontname="Helvetica"];');

  String node(String file, String label) {
    final dead = unreachable.contains(file)
        ? ', style="rounded,dashed", fontcolor="#888888"'
        : '';
    return '${_dot(file)} [label=${_dot(label)}$dead];';
  }

  var cluster = 0;
  for (final feature in layout.features.entries) {
    final name = feature.key;
    if (name == null) {
      for (final file in feature.value) {
        out.writeln('  ${node(file, file)}');
      }
      continue;
    }
    out
      ..writeln('  subgraph "cluster_${cluster++}" {')
      ..writeln('    label=${_dot(name)};');
    for (final file in feature.value) {
      out.writeln('    ${node(file, layout.label(file, name))}');
    }
    out.writeln('  }');
  }

  for (final edge in layout.edges) {
    final style = layout.inCycle(edge) || forbidden.contains(edge)
        ? ' [color="#dd3333", penwidth=2]'
        : '';
    out.writeln('  ${_dot(edge.$1)} -> ${_dot(edge.$2)}$style;');
  }
  out.writeln('}');
  return out.toString();
}

/// Everything `--report` knows, as a JSON-ready map.
///
/// [files] is what the report is about — the in-scope files, library or not.
/// `files`, `unreachable` and the two ranked lists hold only those; each of
/// [cycles] is a whole group, since a cycle cut to the files in scope is not
/// a cycle any more; `features` and `coupling` describe the package, because
/// a feature's coupling is to everything outside it. The graph itself is
/// always read whole: fan-in counts an importer that is out of scope, since
/// the import is real either way. [top] caps the two ranked lists.
/// [forbidden] is what [ImportGraph.forbidden] found, as the caller scoped it.
/// [untested] is every library file no test reaches, in scope or not: the list
/// is cut to [files], the count of each feature is of the whole feature.
/// `summary` counts the lists beside it, for a chart to read one object (#314);
/// its `devOnly` is there when [dependencies] is.
/// [cuts] holds the cheapest cut of each of [cycles], by its index; without
/// it the document has no `cuts`, since a null there says a cycle has none.
Map<String, Object?> reportJson(
  ImportGraph graph, {
  required String packageName,
  required Iterable<String> files,
  required List<List<String>> cycles,
  required Iterable<String> unreachable,
  int featureDepth = 1,
  int top = 10,
  Map<String, Object?>? dependencies,
  Iterable<(String, String)> forbidden = const [],
  List<Map<String, Object?>> misplaced = const [],
  Iterable<String> untested = const [],
  List<ImportCut?>? cuts,
}) {
  final untestedIn = countByFeature(graph, untested, featureDepth);
  final scope = files.toSet();
  final fanIn = graph.fanIn();
  final fanOut = graph.fanOut();
  final dead = unreachable.toSet();
  final deadInScope = dead.where(scope.contains).toList()..sort();
  final cycleOf = <String, int>{};
  for (final (index, group) in cycles.indexed) {
    for (final file in group) {
      cycleOf[file] = index;
    }
  }

  List<Map<String, Object>> top10(Map<String, int> counts) => [
        for (final entry in ranked(counts, scope: scope, top: top))
          {'path': entry.key, 'count': entry.value},
      ];

  return {
    'schemaVersion': reportSchemaVersion,
    'package': packageName,
    'featureDepth': featureDepth,
    'summary': {
      'files': scope.length,
      'cycles': cycles.length,
      'unreachable': deadInScope.length,
      'forbidden': forbidden.length,
      if (dependencies?['devOnly'] case final List<Object?> devOnly)
        'devOnly': devOnly.length,
    },
    'files': [
      for (final file in scope.toList()..sort())
        {
          'path': file,
          'library': graph.isLibraryFile(file),
          'feature': graph.featureOf(file, featureDepth),
          'imports': (graph.edges[file] ?? const <String>{}).toList()..sort(),
          'importedBy': fanIn[file] ?? 0,
          'reachable': !dead.contains(file),
          'cycle': cycleOf[file],
        },
    ],
    'cycles': cycles,
    // Beside `cycles`, not in it: its groups are lists of paths, and another
    // shape would be another schemaVersion.
    if (cuts != null) 'cuts': [for (final cut in cuts) cutJson(cut)],
    'unreachable': deadInScope,
    'forbidden': [
      for (final (from, to) in forbidden) {'from': from, 'to': to},
    ],
    'misplaced': misplaced,
    'untested': [
      for (final file in untested.toList()..sort())
        if (scope.contains(file)) file,
    ],
    'metrics': {
      'mostImported': top10(fanIn),
      'mostImporting': top10(fanOut),
      'features': [
        for (final feature in graph.features(featureDepth))
          {
            'name': feature.name,
            'files': feature.files,
            'afferent': feature.afferent,
            'efferent': feature.efferent,
            'instability': feature.instability,
            'untested': untestedIn[feature.name] ?? 0,
          },
      ],
      'coupling': [
        for (final pair in graph.coupling(featureDepth))
          {'from': pair.from, 'to': pair.to, 'edges': pair.edges},
      ],
    },
    if (dependencies != null) 'dependencies': dependencies,
  };
}

/// How many entries of a list [shortReport] keeps.
const shortReportLimit = 20;

/// [report], the document of `--report`, in the form an agent can read whole
/// (`--short`, #435): without `files`, one entry for each file, and, when it
/// has `since`, with `summary` and `since` as its only findings.
///
/// Every other list, at any depth, is cut to [shortReportLimit] entries, each
/// group of `cycles` too. A cut one has `<its key>LeftOut` right after it, so
/// it is not read as the whole answer (#404): how many entries are `shown`, the
/// `total`, and where the `rest` is. `sizes`, there when a group was cut, is
/// how many files each group shown has.
Map<String, Object?> shortReport(Map<String, Object?> report) {
  final since = report.containsKey('since');
  return _cutLists({
    for (final MapEntry(:key, :value) in report.entries)
      if (key != 'files' &&
          (!since ||
              const {
                'schemaVersion',
                'package',
                'featureDepth',
                'summary',
                'since',
              }.contains(key)))
        key: value,
  });
}

Map<String, Object?> _cutLists(Map<String, Object?> map) {
  final short = <String, Object?>{};
  for (final MapEntry(:key, :value) in map.entries) {
    if (value is! List<Object?>) {
      short[key] = value is Map<String, Object?> ? _cutLists(value) : value;
      continue;
    }
    final shown = value.take(shortReportLimit).toList();
    final groups = shown.whereType<List<Object?>>();
    final groupCut = groups.any((group) => group.length > shortReportLimit);
    short[key] = [
      for (final item in shown)
        switch (item) {
          final Map<String, Object?> entry => _cutLists(entry),
          final List<Object?> group => group.take(shortReportLimit).toList(),
          _ => item,
        },
    ];
    if (shown.length < value.length || groupCut) {
      short['${key}LeftOut'] = {
        'shown': shown.length,
        'total': value.length,
        if (groupCut) 'sizes': [for (final group in groups) group.length],
        'rest': '"full": true in import_report, or --report --format=json '
            'without --short, lists them all'
            '${groupCut ? '; a pattern on the path keeps the whole group a '
                'matching file is in, so that file may be in a group and not '
                'among the $shortReportLimit shown' : ''}',
      };
    }
  }
  return short;
}

/// [cut] as an entry of `cuts` in the JSON of `--report`.
Map<String, Object?>? cutJson(ImportCut? cut) => cut == null
    ? null
    : {
        'from': cut.from,
        'to': cut.to,
        'directives': [
          for (final (:path, :line) in cut.directives)
            {'path': path, 'line': line},
        ],
      };

/// [cut] in the words `--report` and its SARIF print.
String describeCut(ImportCut cut) {
  final count = cut.directives.length;
  return 'cheapest cut: ${cut.from} → ${cut.to} '
      '($count ${count == 1 ? 'import' : 'imports'}'
      '${cut.back == 0 ? '' : ', against ${cut.back} the other way'}'
      '${cut.partial ? '; a cycle can remain, run the report again' : ''})';
}

/// How many of [files] each feature at [depth] holds, those with none left
/// out.
Map<String, int> countByFeature(
  ImportGraph graph,
  Iterable<String> files,
  int depth,
) {
  final counts = <String, int>{};
  for (final file in files) {
    final feature = graph.featureOf(file, depth);
    if (feature != null) counts[feature] = (counts[feature] ?? 0) + 1;
  }
  return counts;
}

/// What fails `--report --exit-if-changed` — import cycles, imports a
/// `forbidden_imports` rule forbids, files no entry point reaches, dev-only
/// imports — as a SARIF 2.1.0 log, for
/// `github/codeql-action/upload-sarif`: code scanning lists each result and
/// marks it in a pull request.
///
/// It takes what the text report prints: [cycles] are the groups that touch
/// the scope, [forbidden] the (importer, target) edges a rule forbids,
/// [unreachable] the dead files in scope, [devOnly] package -> the in-scope
/// files that import it. A result sits on line 1 of one file — the first of
/// the cycle's walk, the importer, the dead file, each importing file — named
/// by
/// an absolute `file:` URI under [root], the project's directory:
/// `upload-sarif` makes it relative to the checkout, so a package in a
/// subfolder of the repository is placed right, where a project-relative path
/// would be read from the repository root. Unused and test-only dependencies
/// are warnings, so they are left out here as they are left out of the exit
/// code. A file in another feature's folder is a warning too, but one with a
/// place in the code: [misplaced], path -> who uses it, is one `note` each.
/// [cuts] holds the cheapest cut of each of [cycles], by its index, which the
/// message of its result names.
Map<String, Object?> reportSarif(
  ImportGraph graph, {
  required String root,
  required List<List<String>> cycles,
  required Iterable<String> unreachable,
  Iterable<(String, String)> forbidden = const [],
  Map<String, List<String>> devOnly = const {},
  Map<String, String> misplaced = const {},
  List<ImportCut?> cuts = const [],
}) {
  Map<String, Object?> result(String rule, String file, String message) => {
        'ruleId': rule,
        'message': {'text': message},
        'locations': [
          {
            'physicalLocation': {
              // A URI, not a path: a space or a `#` in a file name is escaped.
              'artifactLocation': {'uri': '${Uri.file('$root/$file')}'},
              'region': {'startLine': 1},
            },
          },
        ],
      };

  Map<String, Object?> cycle(List<String> group, ImportCut? cut) {
    final walk = graph.cycleWalk(group);
    final rest = group.length - walk.length;
    return result(
      'import-cycle',
      walk.first,
      'These files import each other: ${walk.join(' → ')} → ${walk.first}'
          '${rest > 0 ? ' (+$rest more in this group)' : ''}.'
          '${cut == null ? '' : ' The ${describeCut(cut)}: '
              '${cut.directives.map((d) => '${d.path}:${d.line}').join(', ')}.'}',
    );
  }

  return {
    r'$schema': 'https://json.schemastore.org/sarif-2.1.0.json',
    'version': '2.1.0',
    'runs': [
      {
        'tool': {
          'driver': {
            'name': 'tidy_imports',
            'version': packageVersion,
            'informationUri':
                'https://github.com/Franklyn-R-Silva/tidy_imports',
            'rules': _sarifRules,
          },
        },
        'results': [
          for (final (index, group) in cycles.indexed)
            cycle(group, cuts.elementAtOrNull(index)),
          for (final file in unreachable)
            result(
              'unreachable-file',
              file,
              'No entry point reaches this file. build_runner, reflection '
                  'and dynamic loading are invisible to the import graph — '
                  'read before deleting.',
            ),
          for (final (from, to) in forbidden)
            result(
              'forbidden-import',
              from,
              'This file imports $to, which a forbidden_imports rule forbids.',
            ),
          for (final entry in devOnly.entries)
            for (final file in entry.value)
              result(
                'dev-only-import',
                file,
                '${entry.key} is imported here but declared only in '
                    'dev_dependencies, so nobody who depends on this package '
                    'can build it. Move it to dependencies.',
              ),
          for (final entry in misplaced.entries)
            result(
              'misplaced-file',
              entry.key,
              "This file lives in another feature's code: ${entry.value}.",
            ),
        ],
      },
    ],
  };
}

const _findings =
    'https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#findings';

/// The kinds of [reportSarif] result. Code scanning requires each
/// rule's descriptions and help.
const _sarifRules = [
  {
    'id': 'import-cycle',
    'name': 'ImportCycle',
    'shortDescription': {'text': 'Files that import each other'},
    'fullDescription': {
      'text': 'Dart allows import cycles, so nothing in the toolchain points '
          'them out — but files in a cycle cannot be read, tested or moved '
          'apart independently.',
    },
    'help': {
      'text': 'Follow the walk in the message and cut one of its imports, '
          'usually by moving what both files need into a third. When the '
          'cycle crosses features, the message names the cheapest cut.',
    },
    'helpUri': _findings,
    'defaultConfiguration': {'level': 'error'},
  },
  {
    'id': 'unreachable-file',
    'name': 'UnreachableFile',
    'shortDescription': {'text': 'A file no entry point reaches'},
    'fullDescription': {
      'text': 'No chain of import, export or part leads from an entry point '
          'to this file.',
    },
    'help': {
      'text': 'Delete it if nothing uses it. Code reached by build_runner, '
          'reflection or dynamic loading is invisible to the import graph: '
          'list such a file under report_roots instead.',
    },
    'helpUri': _findings,
    'defaultConfiguration': {'level': 'warning'},
  },
  {
    'id': 'forbidden-import',
    'name': 'ForbiddenImport',
    'shortDescription': {'text': 'An import a forbidden_imports rule forbids'},
    'fullDescription': {
      'text': 'The importing file matches the `from` of a forbidden_imports '
          'rule and the imported file its `to`: a boundary such as "domain/ '
          'does not import data/" is broken.',
    },
    'help': {
      'text': 'Move what the import needs to a place the rule allows, or '
          'invert the dependency.',
    },
    'helpUri':
        'https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#imports-a-rule-forbids',
    'defaultConfiguration': {'level': 'error'},
  },
  {
    'id': 'dev-only-import',
    'name': 'DevOnlyImport',
    'shortDescription': {
      'text': 'A dev dependency imported under lib/, bin/ or hook/',
    },
    'fullDescription': {
      'text': 'The package is declared only in dev_dependencies. It builds '
          'here, where dev dependencies resolve; nobody who depends on this '
          'package can build it.',
    },
    'help': {'text': 'Move the package to dependencies in pubspec.yaml.'},
    'helpUri':
        'https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#checking-imports-against-pubspecyaml',
    'defaultConfiguration': {'level': 'error'},
  },
  {
    'id': 'misplaced-file',
    'name': 'MisplacedFile',
    'shortDescription': {'text': "A file in another feature's folder"},
    'fullDescription': {
      'text': 'Only one other feature imports this file, and its own does '
          'not; or two or more other features import it.',
    },
    'help': {
      'text': 'Move it where it is used, or to shared_folder, with the '
          '--move command the text report prints.',
    },
    'helpUri': _misplacedHelp,
    'defaultConfiguration': {'level': 'note'},
  },
];

const _misplacedHelp =
    'https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#files-in-another-features-folder';

/// [message] as a GitHub Actions `::error` workflow command on line 1 of
/// [file], so GitHub marks the file in the pull request.
///
/// Escaped as `@actions/core` escapes: `%`, CR and LF everywhere, and also
/// `:` and `,` in the file, where they would end the property early.
String githubError(String file, String message) {
  String data(String text) => text
      .replaceAll('%', '%25')
      .replaceAll('\r', '%0D')
      .replaceAll('\n', '%0A');
  final property = data(file).replaceAll(':', '%3A').replaceAll(',', '%2C');
  return '::error file=$property,line=1::${data(message)}';
}

/// The [top] highest counts among the files in [scope], highest first and by
/// path within a tie, leaving out zeroes — the "most imported" and "imports
/// the most" lists, shared by the text report and the JSON so the two cannot
/// disagree.
List<MapEntry<String, int>> ranked(
  Map<String, int> counts, {
  required Set<String> scope,
  int top = 10,
}) =>
    (counts.entries.where((e) => e.value > 0 && scope.contains(e.key)).toList()
          ..sort((a, b) {
            final byCount = b.value.compareTo(a.value);
            return byCount != 0 ? byCount : a.key.compareTo(b.key);
          }))
        .take(top)
        .toList();

/// What both drawings share: which files, grouped how, joined by which edges.
class _Layout {
  /// Drawn files, in path order.
  final List<String> files;

  /// Feature name (null: no feature) -> its files, features in name order.
  final Map<String?, List<String>> features;

  /// File -> `n<index>`.
  final Map<String, String> id;

  /// Every edge between two drawn files, in (from, to) order.
  final List<(String, String)> edges;

  final Map<String, int> _cycleOf;

  factory _Layout(
    ImportGraph graph,
    Iterable<String> nodes,
    int depth,
    List<List<String>> cycles,
  ) {
    final files = nodes.toSet().toList()..sort();
    final drawn = files.toSet();

    final grouped = <String?, List<String>>{};
    for (final file in files) {
      grouped.putIfAbsent(graph.featureOf(file, depth), () => []).add(file);
    }
    final names = grouped.keys.toList()
      ..sort((a, b) => a == null
          ? 1
          : b == null
              ? -1
              : a.compareTo(b));

    final edges = <(String, String)>[
      for (final from in files)
        for (final to
            in (graph.edges[from] ?? const <String>{}).toList()..sort())
          if (drawn.contains(to)) (from, to),
    ];

    final cycleOf = <String, int>{};
    for (final (index, group) in cycles.indexed) {
      for (final file in group) {
        cycleOf[file] = index;
      }
    }

    return _Layout._(
      files,
      {for (final name in names) name: grouped[name]!},
      {for (final (index, file) in files.indexed) file: 'n$index'},
      edges,
      cycleOf,
    );
  }

  _Layout._(this.files, this.features, this.id, this.edges, this._cycleOf);

  /// Whether both ends of [edge] sit in the same import cycle.
  bool inCycle((String, String) edge) {
    final group = _cycleOf[edge.$1];
    return group != null && group == _cycleOf[edge.$2];
  }

  /// [file] as shown inside the box of [feature]: the rest of its path.
  String label(String file, String feature) =>
      file.startsWith('$feature/') ? file.substring(feature.length + 1) : file;
}

/// Text inside a Mermaid `["…"]` label: a double quote would end it.
String _mermaid(String text) => text.replaceAll('"', '#quot;');

/// A quoted DOT id or string.
String _dot(String text) =>
    '"${text.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
