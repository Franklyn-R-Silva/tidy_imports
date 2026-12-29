// Project imports:
import 'package:tidy_imports/src/config.dart';
import 'package:tidy_imports/src/graph.dart';

/// The folder names `--suggest-rules` reads as layers (#310), wherever they
/// sit: `lib/domain/` and `lib/features/auth/domain/` are both `/domain/`.
const layerNames = [
  'application',
  'bloc',
  'data',
  'domain',
  'infrastructure',
  'presentation',
  'ui',
];

/// The fewest files under `lib/` a layer or a feature needs before a rule
/// that names it is suggested: two small folders that never import each other
/// may only not have needed to yet.
const minRuleFiles = 3;

/// A `forbidden_imports` rule the project already keeps, and what it rests
/// on: no import from the [fromFiles] files under `lib/` its `from` matches
/// to the [toFiles] its `to` matches. [kind] is `layer` or `feature`.
typedef SuggestedRule = ({
  ForbiddenImport rule,
  String kind,
  int fromFiles,
  int toFiles,
});

/// The rules [graph] already keeps (#310): every ordered pair of
/// [layerNames] folders and, with [features], of features at [depth], with no
/// import from the first to the second. Both hold [minRuleFiles] files under
/// `lib/` or more and no file in common (one nested in the other), and a rule
/// in [existing] is not suggested again.
///
/// The imports are those of the whole graph, tests and tools included, read
/// with the patterns the rule will use: no suggestion breaks the day it is
/// written. A feature whose folder holds another feature is left out, since
/// its pattern would match both.
List<SuggestedRule> suggestRules(
  ImportGraph graph, {
  required List<ForbiddenImport> existing,
  required int depth,
  required bool features,
}) {
  final featureNames = [
    if (features)
      for (final feature in graph.features(depth)) feature.name,
  ];
  final groups = [
    for (final name in layerNames) (pattern: '/$name/', kind: 'layer'),
    for (final name in featureNames)
      if (!featureNames.any((other) => other.startsWith('$name/')))
        (pattern: '^/${RegExp.escape(name)}/', kind: 'feature'),
  ];

  final files = {
    ...graph.edges.keys,
    for (final targets in graph.edges.values) ...targets,
  };
  final matched = {
    for (final group in groups)
      group.pattern: {
        for (final file in files)
          if (RegExp(group.pattern).hasMatch('/$file')) file,
      },
  };
  int inLib(String pattern) =>
      matched[pattern]!.where(graph.isLibraryFile).length;
  final kept = [
    for (final group in groups)
      if (inLib(group.pattern) >= minRuleFiles) group,
  ];

  // The groups of each file, so the edges are read once.
  final groupsOf = <String, List<String>>{};
  for (final group in kept) {
    for (final file in matched[group.pattern]!) {
      (groupsOf[file] ??= []).add(group.pattern);
    }
  }
  final crossed = {
    for (final MapEntry(key: from, value: targets) in graph.edges.entries)
      for (final to in targets)
        for (final a in groupsOf[from] ?? const <String>[])
          for (final b in groupsOf[to] ?? const <String>[]) (a, b),
  };

  return [
    for (final a in kept)
      for (final b in kept)
        if (a.kind == b.kind &&
            a.pattern != b.pattern &&
            !crossed.contains((a.pattern, b.pattern)) &&
            matched[a.pattern]!.intersection(matched[b.pattern]!).isEmpty &&
            !existing
                .any((rule) => rule.from == a.pattern && rule.to == b.pattern))
          (
            rule: ForbiddenImport(a.pattern, b.pattern),
            kind: a.kind,
            fromFiles: inLib(a.pattern),
            toFiles: inLib(b.pattern),
          ),
  ];
}
