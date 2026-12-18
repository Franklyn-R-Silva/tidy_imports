// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/config.dart';
import 'package:tidy_imports/src/graph.dart';
import 'package:tidy_imports/src/suggest_rules.dart';

void main() {
  /// Three files in each folder, each file importing what [imports] says its
  /// folder imports: `{'lib/data': ['lib/domain']}`.
  ImportGraph graphOf(
          List<String> folders, Map<String, List<String>> imports) =>
      ImportGraph({
        for (final folder in folders)
          for (var i = 0; i < 3; i++)
            '$folder/f$i.dart': {
              for (final target in imports[folder] ?? const <String>[])
                '$target/f$i.dart',
            },
      });

  List<String> suggested(
    ImportGraph graph, {
    List<ForbiddenImport> existing = const [],
    bool features = false,
    int depth = 1,
  }) {
    final rules = suggestRules(graph,
        existing: existing, depth: depth, features: features);
    // What a suggestion rests on: written down, it forbids nothing today.
    expect(graph.forbidden([for (final s in rules) s.rule.compile()]), isEmpty);
    return [for (final s in rules) '${s.rule.from} -> ${s.rule.to}'];
  }

  test('suggests the layer pairs with no import between them', () {
    final graph = graphOf(
      ['lib/data', 'lib/domain', 'lib/features/auth/presentation'],
      {
        'lib/data': ['lib/domain'],
        'lib/features/auth/presentation': ['lib/domain'],
      },
    );

    expect(suggested(graph), [
      '/data/ -> /presentation/',
      '/domain/ -> /data/',
      '/domain/ -> /presentation/',
      '/presentation/ -> /data/',
    ]);
  });

  test('says what each suggestion rests on', () {
    final rule = suggestRules(
      graphOf([
        'lib/data',
        'lib/domain'
      ], {
        'lib/data': ['lib/domain'],
      }),
      existing: [],
      depth: 1,
      features: false,
    ).single;

    expect(rule.rule.from, '/domain/');
    expect(rule.rule.to, '/data/');
    expect(rule.kind, 'layer');
    expect((rule.fromFiles, rule.toFiles), (3, 3));
  });

  test('an import from a test keeps a pair from being suggested', () {
    final graph = ImportGraph({
      ...graphOf(['lib/data', 'lib/domain'], {}).edges,
      'test/domain/f_test.dart': {'lib/data/f0.dart'},
    });

    expect(suggested(graph), ['/data/ -> /domain/']);
  });

  test('a layer with fewer than minRuleFiles files under lib/ is no layer', () {
    final graph = ImportGraph({
      ...graphOf(['lib/domain'], {}).edges,
      'lib/data/a.dart': {},
      'lib/data/b.dart': {},
      // Not under lib/: they do not make the layer.
      'test/data/a.dart': {},
      'test/data/b.dart': {},
    });

    expect(suggested(graph), isEmpty);
  });

  test('folders nested in one another are not paired', () {
    final graph = graphOf(
      ['lib/presentation', 'lib/presentation/bloc'],
      {},
    );

    expect(suggested(graph), isEmpty);
  });

  test('a rule already in the config is not suggested again', () {
    final graph = graphOf([
      'lib/data',
      'lib/domain'
    ], {
      'lib/data': ['lib/domain'],
    });

    expect(
      suggested(graph, existing: const [ForbiddenImport('/domain/', '/data/')]),
      isEmpty,
    );
  });

  test('features are paired only when asked, the root left out', () {
    final graph = graphOf(
      ['lib', 'lib/features/auth', 'lib/features/cart'],
      {
        'lib/features/cart': ['lib/features/auth'],
      },
    );

    expect(suggested(graph, depth: 2), isEmpty);
    expect(suggested(graph, depth: 2, features: true), [
      r'^/lib/features/auth/ -> ^/lib/features/cart/',
    ]);
  });
}
