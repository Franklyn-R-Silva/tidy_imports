// Dart imports:
import 'dart:convert';
import 'dart:io';

// Package imports:
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

// Project imports:
import 'package:tidy_imports/src/config.dart';
import 'package:tidy_imports/src/pubspec_sort.dart';
import 'package:tidy_imports/src/sort.dart';

void main() {
  group('custom tiers (#81)', () {
    test('groups matching package imports into their own tier', () {
      final lines = [
        "import 'package:flutter/material.dart';",
        "import 'package:acme_shared/utils.dart';",
        "import 'package:http/http.dart';",
        "import 'package:demo/app.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(customTiers: const [
            CustomTier('Shared imports:', 'package:acme_')
          ]));

      expect(result.updated, isTrue);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Flutter imports:
import 'package:flutter/material.dart';

// Package imports:
import 'package:http/http.dart';

// Shared imports:
import 'package:acme_shared/utils.dart';

// Project imports:
import 'package:demo/app.dart';

void main() {}
''',
      );
    });

    test('re-running an already-sorted tier file makes no change', () {
      final sorted = '''
// Package imports:
import 'package:http/http.dart';

// Shared imports:
import 'package:acme_shared/utils.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(customTiers: const [
            CustomTier('Shared imports:', 'package:acme_')
          ]));

      expect(result.updated, isFalse);
    });

    test('a note below the block named like a tier is not a header (#116)', () {
      const file = '''
// Firebase
import 'package:firebase_core/firebase_core.dart';

// Firebase
final app = Firebase.app();
''';

      final result = sortImports(file.split('\n'), 'demo',
          options: SortOptions(
              customTiers: const [CustomTier('Firebase', 'package:firebase')]));

      expect(result.updated, isFalse,
          reason: 'only a `… imports:` label below the block is an emptied '
              "group's; the second `// Firebase` is the code's own note");
    });

    test('a name with trailing whitespace survives dart format (#108)', () {
      for (final name in ['Shared imports: ', '', 'Shared imports:\n']) {
        for (final emojis in [false, true]) {
          final tiers = [CustomTier(name, 'package:acme_')];
          final first = sortImports([
            "import 'package:acme_shared/utils.dart';",
            "import 'package:http/http.dart';",
            '',
            'void main() {}',
          ], 'demo', options: SortOptions(emojis: emojis, customTiers: tiers));
          // `dart format` trims trailing whitespace from every line.
          final formatted =
              first.sortedFile.split('\n').map((l) => l.trimRight()).toList();

          expect(
            sortImports(formatted, 'demo',
                    options: SortOptions(emojis: emojis, customTiers: tiers))
                .updated,
            isFalse,
            reason: 'name ${jsonEncode(name)}, emojis $emojis: a header the '
                'formatter has trimmed is still ours, or every run stacks '
                'another one',
          );
        }
      }
    });

    test('a header an earlier version wrote untrimmed is still ours (#108)',
        () {
      final result = sortImports([
        '// Package imports:',
        "import 'package:http/http.dart';",
        '',
        '// Shared imports: ',
        "import 'package:acme_shared/utils.dart';",
        '',
        'void main() {}',
      ], 'demo',
          options: SortOptions(customTiers: const [
            CustomTier('Shared imports: ', 'package:acme_')
          ]));

      expect(result.sortedFile, '''
// Package imports:
import 'package:http/http.dart';

// Shared imports:
import 'package:acme_shared/utils.dart';

void main() {}
''');
    });
  });

  group('group project imports by folder (#69)', () {
    test('inserts a blank line between different project subfolders', () {
      final lines = [
        "import 'package:demo/aaa/foo.dart';",
        "import 'package:demo/bbb/baz.dart';",
        "import 'package:demo/aaa/bar.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(groupProjectByFolder: true));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/aaa/bar.dart';
import 'package:demo/aaa/foo.dart';

import 'package:demo/bbb/baz.dart';

void main() {}
''',
      );
    });

    test('re-running a folder-grouped file makes no change', () {
      final sorted = '''
// Project imports:
import 'package:demo/aaa/bar.dart';
import 'package:demo/aaa/foo.dart';

import 'package:demo/bbb/baz.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(groupProjectByFolder: true));

      expect(result.updated, isFalse);
    });
  });

  group('separate relative imports (#1)', () {
    test('inserts a blank line before relative project imports', () {
      final lines = [
        "import 'package:demo/home.dart';",
        "import 'another_file.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/home.dart';

import 'another_file.dart';

void main() {}
''',
      );
    });

    test('re-running a separated file makes no change', () {
      final sorted = '''
// Project imports:
import 'package:demo/home.dart';

import 'another_file.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo');

      expect(result.updated, isFalse);
    });

    test('is a no-op when blank lines are off', () {
      final lines = [
        "import 'package:demo/home.dart';",
        "import 'another_file.dart';",
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(noBlankLines: true));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/home.dart';
import 'another_file.dart';

void main() {}
''',
      );
    });

    test('adds no leading blank line when every import is relative', () {
      final lines = [
        "import 'b.dart';",
        "import 'a.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'a.dart';
import 'b.dart';

void main() {}
''',
      );
    });

    test('adds no trailing blank line when there are no relative imports', () {
      final lines = [
        "import 'package:demo/b.dart';",
        "import 'package:demo/a.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/a.dart';
import 'package:demo/b.dart';

void main() {}
''',
      );
    });

    test('does not stack a second blank line on top of folder grouping', () {
      final lines = [
        "import 'package:demo/aaa/foo.dart';",
        "import 'b.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(groupProjectByFolder: true));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/aaa/foo.dart';

import 'b.dart';

void main() {}
''',
      );
    });

    test('separates relative test doubles too', () {
      final lines = [
        "import 'fake_repo.dart';",
        "import 'package:demo/mock_service.dart';",
        "import 'package:demo/z.dart';",
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(testImports: true));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/z.dart';

// Test imports:
import 'package:demo/mock_service.dart';

import 'fake_repo.dart';

void main() {}
''',
      );
    });
  });

  group('no blank lines (#80)', () {
    test('omits separators between groups', () {
      final lines = [
        "import 'package:http/http.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(noBlankLines: true));

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';
// Package imports:
import 'package:http/http.dart';

void main() {}
''',
      );
    });
  });

  group('pubspec sort (#89)', () {
    test('sorts dependency sections alphabetically', () {
      const input = '''
name: demo
dependencies:
  zebra: ^1.0.0
  alpha: ^2.0.0
dev_dependencies:
  test: ^1.0.0
  build: ^2.0.0
''';

      expect(
        sortPubspec(input),
        '''
name: demo
dependencies:
  alpha: ^2.0.0
  zebra: ^1.0.0
dev_dependencies:
  build: ^2.0.0
  test: ^1.0.0
''',
      );
    });

    test('preserves nested dependency blocks and leading comments', () {
      const input = '''
name: demo
dependencies:
  zebra: ^1.0.0
  # pin alpha
  alpha: ^2.0.0
  mango:
    git:
      url: https://example.com
''';

      expect(
        sortPubspec(input),
        '''
name: demo
dependencies:
  # pin alpha
  alpha: ^2.0.0
  mango:
    git:
      url: https://example.com
  zebra: ^1.0.0
''',
      );
    });

    test('already-sorted pubspec is returned unchanged', () {
      const input = '''
name: demo
dependencies:
  alpha: ^1.0.0
  zebra: ^2.0.0
''';

      expect(sortPubspec(input), input);
    });

    test('a blank line inside a dependency keeps its values with it', () {
      const input = '''
name: demo
dependencies:
  zeta:
    git:
      url: https://example.com/zeta.git

      ref: main
  alpha: ^1.0.0
''';

      expect(
        sortPubspec(input),
        '''
name: demo
dependencies:
  alpha: ^1.0.0
  zeta:
    git:
      url: https://example.com/zeta.git

      ref: main
''',
        reason: 'stopping at the blank line handed `ref: main` to alpha, and '
            'the pubspec that came out no longer parsed',
      );
    });

    test('a comment inside a dependency keeps its values with it', () {
      const input = '''
name: demo
dependencies:
  zeta:
  # pinned until the next release
    version: ^1.0.0
  alpha: ^1.0.0
''';

      expect(
        sortPubspec(input),
        '''
name: demo
dependencies:
  alpha: ^1.0.0
  zeta:
  # pinned until the next release
    version: ^1.0.0
''',
      );
    });

    test('a sorted pubspec without a final newline is left as it is', () {
      const input = 'name: demo\ndependencies:\n  a: ^1.0.0\n  b: ^1.0.0';

      expect(sortPubspec(input), input);
    });

    test('a CRLF pubspec stays CRLF on every line it reorders', () {
      const input = 'name: demo\r\ndependencies:\r\n  b: ^1.0.0\r\n  a: ^1.0.0';

      expect(
        sortPubspec(input),
        'name: demo\r\ndependencies:\r\n  a: ^1.0.0\r\n  b: ^1.0.0',
      );
    });

    test('a quoted name sorts by the name, not the quote (#112)', () {
      const sorted = 'name: demo\n'
          'dependencies:\n'
          '  meta: any\n'
          '  "path": any\n'
          "  'yaml': any\n";

      expect(
        sortPubspec(sorted),
        sorted,
        reason: 'the sort_pub_dependencies lint reads the name inside the '
            'quotes, and moving it to the top is the order it reports',
      );
      expect(
        sortPubspec('name: demo\n'
            'dependencies:\n'
            "  'yaml': any\n"
            '  "path": any\n'
            '  meta: any\n'),
        sorted,
      );
    });

    test('keeps a section whose alias would sort above its anchor (#151)', () {
      const input = 'name: demo\n'
          'dependencies:\n'
          '  zeta: &v ^1.0.0\n'
          '  alpha: *v\n'
          'dev_dependencies:\n'
          '  d: *v\n'
          '  c: any\n'
          'dependency_overrides:\n'
          '  y: &w\n'
          '    git: https://example.com/a.git?x=1&b=2\n'
          '  x: any\n';
      final unsortable = <String>[];

      final result = sortPubspec(input, onUnsortable: unsortable.add);

      expect(unsortable, ['dependencies']);
      expect(
        result,
        'name: demo\n'
        'dependencies:\n'
        '  zeta: &v ^1.0.0\n'
        '  alpha: *v\n'
        'dev_dependencies:\n'
        '  c: any\n'
        '  d: *v\n'
        'dependency_overrides:\n'
        '  x: any\n'
        '  y: &w\n'
        '    git: https://example.com/a.git?x=1&b=2\n',
        reason: 'an alias of an anchor in another section, and a & in a URL, '
            'do not hold a section back',
      );
      expect(loadYaml(result), isA<YamlMap>());
    });

    test('an alias under its anchor in the same entry sorts (#258)', () {
      const input = 'name: demo\n'
          'dependencies:\n'
          '  zeta: ^1.0.0\n'
          '  alpha:\n'
          '    git:\n'
          '      url: &repo https://example.com/r.git\n'
          '      path: *repo\n';
      final unsortable = <String>[];

      final result = sortPubspec(input, onUnsortable: unsortable.add);

      expect(unsortable, isEmpty);
      expect(
        result,
        'name: demo\n'
        'dependencies:\n'
        '  alpha:\n'
        '    git:\n'
        '      url: &repo https://example.com/r.git\n'
        '      path: *repo\n'
        '  zeta: ^1.0.0\n',
      );
      expect(loadYaml(result), isA<YamlMap>());
    });

    test('a comment after the section header does not hide the section', () {
      const input = 'name: demo\n'
          'dependencies: # runtime\n'
          '  b: ^1.0.0\n'
          '  a: ^1.0.0\n'
          'dev_dependencies:   # tooling\n'
          '  d: ^1.0.0\n'
          '  c: ^1.0.0\n';

      expect(
        sortPubspec(input),
        'name: demo\n'
        'dependencies: # runtime\n'
        '  a: ^1.0.0\n'
        '  b: ^1.0.0\n'
        'dev_dependencies:   # tooling\n'
        '  c: ^1.0.0\n'
        '  d: ^1.0.0\n',
      );
    });

    test('a section indented with four spaces is sorted (#50)', () {
      const input = 'name: demo\n'
          'dependencies:\n'
          '    yaml: ^3.0.0\n'
          '    git_dep:\n'
          '        git:\n'
          '            url: https://example.com/a.git\n'
          '    args: ^2.0.0\n'
          'dev_dependencies:\n'
          '  test: ^1.0.0\n'
          '  lints: ^6.0.0\n';

      expect(
        sortPubspec(input),
        'name: demo\n'
        'dependencies:\n'
        '    args: ^2.0.0\n'
        '    git_dep:\n'
        '        git:\n'
        '            url: https://example.com/a.git\n'
        '    yaml: ^3.0.0\n'
        'dev_dependencies:\n'
        '  lints: ^6.0.0\n'
        '  test: ^1.0.0\n',
        reason: 'every entry read as a comment, so nothing moved and '
            '--exit-if-changed passed',
      );
    });

    test('a column-0 comment inside a section travels with its entry (#51)',
        () {
      const input = 'name: demo\n'
          'dependencies:\n'
          '  yaml: ^3.0.0\n'
          '# networking\n'
          '  http: ^1.0.0\n'
          '  args: ^2.0.0\n'
          '\n'
          '# tooling\n'
          'dev_dependencies:\n'
          '  test: ^1.0.0\n';

      expect(
        sortPubspec(input),
        'name: demo\n'
        'dependencies:\n'
        '  args: ^2.0.0\n'
        '# networking\n'
        '  http: ^1.0.0\n'
        '  yaml: ^3.0.0\n'
        '\n'
        '# tooling\n'
        'dev_dependencies:\n'
        '  test: ^1.0.0\n',
        reason: 'the comment ended the section, so the entries under it were '
            'never sorted; the one above the next section stays there',
      );
    });
  });

  group('test imports (fake_/mock_)', () {
    test('splits project test doubles into their own group', () {
      final lines = [
        "import 'package:demo/app.dart';",
        "import 'fake_cliente_details_repository.dart';",
        "import 'package:demo/mock_auth_service.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(testImports: true));

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/app.dart';

// Test imports:
import 'package:demo/mock_auth_service.dart';

import 'fake_cliente_details_repository.dart';

void main() {}
''',
      );
    });

    test('is off by default', () {
      final lines = [
        "import 'fake_repo.dart';",
        "import 'package:demo/app.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/app.dart';

import 'fake_repo.dart';

void main() {}
''',
      );
    });

    test('leaves third-party packages named like doubles alone', () {
      final lines = [
        "import 'package:fake_async/fake_async.dart';",
        "import 'package:mock_web_server/mock_web_server.dart';",
        "import 'package:demo/app.dart';",
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(testImports: true));

      expect(
        result.sortedFile,
        '''
// Package imports:
import 'package:fake_async/fake_async.dart';
import 'package:mock_web_server/mock_web_server.dart';

// Project imports:
import 'package:demo/app.dart';

void main() {}
''',
      );
    });

    test('honors custom prefixes', () {
      final lines = [
        "import 'stub_gateway.dart';",
        "import 'fake_repo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(
              testImports: true, testImportPrefixes: const ['stub_']));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'fake_repo.dart';

// Test imports:
import 'stub_gateway.dart';

void main() {}
''',
      );
    });

    test('writes the emoji label when emojis are on', () {
      final result = sortImports(
          ["import 'fake_repo.dart';", '', 'void main() {}'], 'demo',
          options: SortOptions(emojis: true, testImports: true));

      expect(
        result.sortedFile,
        '''
// 🧪 Test imports:
import 'fake_repo.dart';

void main() {}
''',
      );
    });

    test('re-running a file with a test group makes no change', () {
      const sorted = '''
// Project imports:
import 'package:demo/app.dart';

// Test imports:
import 'fake_repo.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(testImports: true));

      expect(result.updated, isFalse);
    });
  });

  group('group comments inside string literals', () {
    test('are left alone (they are content, not import headers)', () {
      final lines = [
        "import 'package:demo/app.dart';",
        '',
        'const sample = \'\'\'',
        '// Dart imports:',
        "import 'dart:io';",
        '\'\'\';',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.sortedFile, contains('// Dart imports:\n'));
      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/app.dart';

const sample = \'\'\'
// Dart imports:
import 'dart:io';
\'\'\';
''',
      );
    });
  });

  group('config (#67)', () {
    test('defaults when config is null', () {
      final config = TidyConfig.fromYaml(null);
      expect(config.emojis, isFalse);
      expect(config.noComments, isFalse);
      expect(config.noBlankLines, isFalse);
      expect(config.sortPubspec, isFalse);
      expect(config.groupProjectByFolder, isFalse);
      expect(config.ignoredFiles, isEmpty);
      expect(config.includeFiles, isEmpty);
      expect(config.customTiers, isEmpty);
      expect(config.testImports, isFalse);
      expect(config.testImportPrefixes, ['fake_', 'mock_']);
      expect(config.sortExports, isFalse);
      expect(config.removeDuplicates, isFalse);
      expect(config.removeUnused, isFalse);
      expect(config.flat, isFalse);
      expect(config.relativeImports, isFalse);
      expect(config.packageImports, isFalse);
    });

    test('include_files reads regexes and defaults to an empty list', () {
      for (final source in ['', 'include_files: []', 'include_files: null']) {
        expect(TidyConfig.fromYaml(loadYaml(source)).includeFiles, isEmpty);
      }
      final config = TidyConfig.fromStandalone(
        loadYaml(r'''
include_files:
  - /apps/
  - ^/scripts/example\.dart$
'''),
      );
      expect(config.includeFiles, ['/apps/', r'^/scripts/example\.dart$']);
      expect(config.issues, isEmpty);
    });

    test('include_files reports invalid types and keeps valid entries', () {
      final scalar = TidyConfig.fromYaml(loadYaml('include_files: /apps/'));
      expect(scalar.includeFiles, isEmpty);
      expect(scalar.issues.single, contains('include_files'));

      final mixed = TidyConfig.fromYaml(
        loadYaml('include_files: [/apps/, 42, /scripts/]'),
      );
      expect(mixed.includeFiles, ['/apps/', '/scripts/']);
      expect(mixed.issues.single, contains('include_files'));
    });

    test('feature_depth defaults to 1 and reads a larger value', () {
      expect(TidyConfig.fromYaml(null).featureDepth, 1);
      expect(TidyConfig.fromYaml(loadYaml('feature_depth: 2')).featureDepth, 2);
    });

    test('a feature_depth below 1 is reported and falls back to 1', () {
      final config = TidyConfig.fromYaml(loadYaml('feature_depth: 0'));

      expect(config.featureDepth, 1);
      expect(config.issues.single, contains('feature_depth'));
    });

    test('feature_notes maps a feature path to one line (#301)', () {
      final config = TidyConfig.fromYaml(loadYaml('''
feature_notes:
  ./lib/features/cart/: Shopping cart,
    checkout and coupons.
  lib\\core: API client.
  lib/auth:
  lib/empty: "  "
  lib/list: [a, b]
'''));

      expect(config.featureNotes, {
        'lib/features/cart': 'Shopping cart, checkout and coupons.',
        'lib/core': 'API client.',
      });
      expect(config.issues, [
        for (final key in ['lib/auth', 'lib/empty', 'lib/list'])
          'option `feature_notes` gives `$key` no line of text. Ignoring it.',
      ]);
      expect(TidyConfig.fromYaml(loadYaml('feature_notes: [a]')).issues, [
        'option `feature_notes` expects a map of feature folders to a line, '
            'but the value is a YamlList. Using the default.',
      ]);
      expect(TidyConfig.fromYaml(null).featureNotes, isEmpty);
    });

    test('shared_folder is a path from the root, its slashes dropped', () {
      String? read(String value) =>
          TidyConfig.fromYaml(loadYaml('shared_folder: $value')).sharedFolder;

      expect(read('lib/core'), 'lib/core');
      expect(read('/lib/core/'), 'lib/core');
      expect(read('/'), isNull);
      expect(read("''"), isNull);
    });

    test('shared_folder is read the way a path is written (#289)', () {
      for (final value in ['./lib/core', r'lib\core', 'lib/./core//']) {
        final config = TidyConfig.fromYaml(loadYaml('shared_folder: $value'));
        expect(config.sharedFolder, 'lib/core', reason: value);
        expect(config.issues, isEmpty, reason: value);
      }
      expect(
        TidyConfig.fromYaml(loadYaml('shared_folder: packages/ui/lib/shared'))
            .sharedFolder,
        'packages/ui/lib/shared',
      );

      // Out of every lib/, a --move there broke the imports of what it moved.
      // A test fixture's lib/ is no package of the project either.
      for (final (value, folder) in [
        ('common', 'common'),
        ('./shared/', 'shared'),
        ('lib/../common', 'lib/../common'),
        ('test/lib/shared', 'test/lib/shared'),
      ]) {
        final config = TidyConfig.fromYaml(loadYaml('shared_folder: $value'));
        expect(config.sharedFolder, isNull, reason: value);
        expect(config.issues, [
          'option `shared_folder` is `$folder`, which is not a folder under a '
              "package's lib/, and lib/ cannot import a file outside it. "
              'Ignoring it.',
        ]);
      }

      // lib/ itself holds every feature: no file would ever be named.
      for (final value in ['lib', './lib/', 'packages/ui/lib']) {
        final config = TidyConfig.fromYaml(loadYaml('shared_folder: $value'));
        expect(config.sharedFolder, isNull, reason: value);
        expect(config.issues.single, contains('which holds every feature'),
            reason: value);
      }
    });

    test('a blank shared_folder is reported, not dropped in silence (#239)',
        () {
      for (final value in ["''", '/', '.', './']) {
        final config = TidyConfig.fromYaml(loadYaml('shared_folder: $value'));
        expect(config.sharedFolder, isNull, reason: value);
        expect(config.issues, [
          'option `shared_folder` names no folder, so a file several '
              'features import gets no --move. Ignoring it.',
        ]);
      }
      expect(TidyConfig.fromYaml(loadYaml('feature_depth: 2')).issues, isEmpty,
          reason: 'no shared_folder at all is not a problem');

      final property = ((jsonDecode(
        File('tidy_imports.schema.json').readAsStringSync(),
      ) as Map<String, dynamic>)['properties']
          as Map<String, dynamic>)['shared_folder'] as Map<String, dynamic>;
      final pattern = RegExp(property['pattern'] as String);
      expect(
        [
          '',
          '/',
          '//',
          '.',
          'common',
          'lib',
          'lib/',
          'lib/../common',
          'mylib/x'
        ].where(pattern.hasMatch),
        isEmpty,
      );
      expect(
        ['lib/core', './lib/core', r'lib\core', 'packages/ui/lib/shared']
            .where((value) => !pattern.hasMatch(value)),
        isEmpty,
      );
    });

    test('a negative group_project_by_folder_depth is reported, not obeyed',
        () {
      final config = TidyConfig.fromYaml(
        loadYaml('group_project_by_folder_depth: -1'),
      );

      expect(config.groupProjectByFolderDepth, 0);
      expect(
        config.issues.single,
        contains('group_project_by_folder_depth'),
        reason: '--group-by-folder-depth refuses -1; the config took it '
            'without a word, even under --strict-config',
      );
    });

    test('reads package_imports', () {
      final config = TidyConfig.fromYaml(loadYaml('package_imports: true'));

      expect(config.packageImports, isTrue);
      expect(config.issues, isEmpty);
    });

    test('rewrite_exports is on until the config turns it off (#424)', () {
      expect(TidyConfig.fromYaml(null).rewriteExports, isTrue);

      final config = TidyConfig.fromYaml(loadYaml('rewrite_exports: false'));

      expect(config.rewriteExports, isFalse);
      expect(config.issues, isEmpty);
    });

    test('relative_imports and package_imports together apply neither', () {
      final config = TidyConfig.fromYaml(
        loadYaml('relative_imports: true\npackage_imports: true'),
      );

      expect(config.relativeImports, isFalse);
      expect(config.packageImports, isFalse);
      expect(
        config.issues.single,
        allOf(contains('relative_imports'), contains('package_imports')),
        reason: 'each undoes the other on every run, so the file asked for '
            'nothing — and saying so beats guessing which one was meant',
      );
    });

    test('separate_relative_imports is on by default', () {
      expect(
        TidyConfig.fromYaml(null).separateRelativeImports,
        isTrue,
        reason: 'dart format 3.13+ writes that blank line itself; off, the '
            'two tools undo each other every run (issue #1)',
      );
    });

    test('separate_relative_imports can be turned off in config', () {
      final config =
          TidyConfig.fromYaml(loadYaml('separate_relative_imports: false'));

      expect(config.separateRelativeImports, isFalse);
    });

    test('reads test import settings', () {
      final config = TidyConfig.fromYaml(
        loadYaml('''
test_imports: true
test_import_prefixes:
  - stub_
'''),
      );
      expect(config.testImports, isTrue);
      expect(config.testImportPrefixes, ['stub_']);
    });

    test('reads separate_relative_imports', () {
      final config = TidyConfig.fromYaml(
        loadYaml('separate_relative_imports: true'),
      );
      expect(config.separateRelativeImports, isTrue);
    });
  });

  group('config diagnostics', () {
    test('a standalone file wrapped in tidy_imports: still configures', () {
      final config = TidyConfig.fromStandalone(
        loadYaml('''
tidy_imports:
  emojis: true
'''),
      );

      expect(
        config.emojis,
        isTrue,
        reason: 'the envelope is the pubspec shape. Read as a standalone file '
            'it used to make every key invisible, so the whole config was '
            'discarded and the run silently fell back to defaults',
      );
    });

    test('the envelope is reported, not swallowed', () {
      final config = TidyConfig.fromStandalone(
        loadYaml('''
tidy_imports:
  emojis: true
'''),
      );

      expect(config.issues, hasLength(1));
      expect(config.issues.single, contains('tidy_imports:'));
    });

    test('a standalone file that does not parse is reported, not thrown', () {
      final temp = Directory.systemTemp.createTempSync('tidy_imports_cfg_');
      addTearDown(() => temp.deleteSync(recursive: true));
      File('${temp.path}/tidy_imports.yaml')
          .writeAsStringSync('emojis: true\n  bad_indent: nope\n');

      final config =
          TidyConfig.load(temp.path, loadYaml('name: demo') as YamlMap);

      expect(
        config.issues.single,
        allOf(contains('not valid YAML'), contains('line 2')),
        reason: 'every other broken config is a sentence. This one threw a '
            'five-line YAML stack trace for a missing colon',
      );
      expect(config.issues.single, endsWith('earlier? Using the defaults.'),
          reason: 'the message ends a sentence already (#213)');
      expect(config.emojis, isFalse, reason: 'and the run goes on');
    });

    test('an empty tidy_imports: key is reported, naming stray options (#154)',
        () {
      final temp = Directory.systemTemp.createTempSync('tidy_imports_cfg_');
      addTearDown(() => temp.deleteSync(recursive: true));

      TidyConfig load(String pubspec) =>
          TidyConfig.load(temp.path, loadYaml(pubspec) as YamlMap);

      expect(
        load('name: demo\ntidy_imports:\nflat: true\nignored_files: [x]\n')
            .issues
            .single,
        allOf(contains('`tidy_imports:` in pubspec.yaml is empty'),
            contains('`flat`, `ignored_files`')),
      );
      expect(load('name: demo\ntidy_imports:\n').issues.single,
          contains('remove the key'));
      expect(load('name: demo\n').issues, isEmpty);
    });

    test('a standalone file written at the top level reports nothing', () {
      final config = TidyConfig.fromStandalone(loadYaml('emojis: true'));

      expect(config.emojis, isTrue);
      expect(config.issues, isEmpty);
    });

    test('the envelope beside another key is not unwrapped', () {
      final config = TidyConfig.fromStandalone(
        loadYaml('''
tidy_imports:
  emojis: true
flat: true
'''),
      );

      expect(
        config.emojis,
        isFalse,
        reason: 'a key that sits beside real options is not an envelope; '
            'guessing which half to read would be worse than saying so',
      );
      expect(config.flat, isTrue);
      expect(config.issues.single, contains('tidy_imports'));
    });

    test('an unknown key is named, not ignored', () {
      final config = TidyConfig.fromYaml(loadYaml('banana: true'));

      expect(config.issues, hasLength(1));
      expect(config.issues.single, contains('banana'));
    });

    test('a near miss suggests the option it almost is', () {
      final config = TidyConfig.fromYaml(loadYaml('sort_export: true'));

      expect(
        config.issues.single,
        contains('sort_exports'),
        reason: 'naming the typo is a warning; naming the fix is a repair',
      );
    });

    test('every option the reader supports passes without a word', () {
      final config = TidyConfig.fromYaml(loadYaml(_everyOption));

      expect(
        config.issues,
        isEmpty,
        reason: 'this is the list drifting from the reader: add an option to '
            'one and not the other and a valid config starts warning',
      );
    });

    test('the JSON Schema lists exactly the options the reader supports (#32)',
        () {
      final schema = jsonDecode(
        File('tidy_imports.schema.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final properties = schema['properties'] as Map<String, dynamic>;

      expect(
        properties.keys.toSet(),
        (loadYaml(_everyOption) as YamlMap).keys.toSet(),
        reason: 'editors validate tidy_imports.yaml against the schema: an '
            'option missing there is underlined as an error in a valid file',
      );
    });

    test('a boolean option given a string reports instead of crashing', () {
      final config = TidyConfig.fromYaml(loadYaml('emojis: "sim"'));

      expect(
        config.emojis,
        isFalse,
        reason: 'the cast used to throw a bare TypeError that named no key, '
            'so the one thing the user needed to know was the one thing the '
            'crash left out',
      );
      expect(config.issues.single, contains('emojis'));
      expect(config.issues.single, contains('boolean'));
    });

    test('a numeric option given a string reports instead of crashing', () {
      final config = TidyConfig.fromYaml(
        loadYaml('group_project_by_folder_depth: "two"'),
      );

      expect(config.groupProjectByFolderDepth, 0);
      expect(config.issues.single, contains('group_project_by_folder_depth'));
    });

    test('a list option given a scalar reports instead of crashing', () {
      final config = TidyConfig.fromYaml(loadYaml('ignored_files: nope'));

      expect(config.ignoredFiles, isEmpty);
      expect(config.issues.single, contains('ignored_files'));
    });

    test('a tier that is not a map reports instead of crashing', () {
      final config = TidyConfig.fromYaml(
        loadYaml('''
tiers:
  - nope
'''),
      );

      expect(config.customTiers, isEmpty);
      expect(config.issues.single, contains('tiers'));
    });

    test('a tier with a blank pattern is skipped, with an issue (#68)', () {
      final config = TidyConfig.fromYaml(
        loadYaml('''
tiers:
  - name: Mine
    pattern: ""
  - name: Spaces
    pattern: "  "
  - name: Acme
    pattern: package:acme_
'''),
      );

      expect(config.customTiers.map((t) => t.name), ['Acme']);
      expect(config.issues, hasLength(2));
      expect(config.issues.first, contains('`Mine`'));
    });

    test(
        'a key with no value and an unknown key in an entry are reported '
        '(#155)', () {
      final config = TidyConfig.fromYaml(loadYaml('''
emojis:
ignored_files:
tiers:
  - name: Co
    patern: package:b
    emoji: x
forbidden_imports:
  - from: a
    to: b
    why: c
'''));

      expect(config.issues, [
        'option `emojis` has no value. Using the default.',
        'option `ignored_files` has no value. Using the default.',
        'unknown key `patern` in the `tiers` entry at position 1. Did you '
            'mean `pattern`? It is being ignored.',
        'unknown key `emoji` in the `tiers` entry at position 1. It is being '
            'ignored.',
        'each `tiers` entry needs `name` and `pattern`, both text. Skipping '
            'the entry named `Co`.',
        'unknown key `why` in the `forbidden_imports` entry at position 1. It '
            'is being ignored.',
      ]);
      expect(config.forbiddenImports, hasLength(1));
    });

    test('a blank test_import_prefixes entry is skipped, with an issue (#113)',
        () {
      final config =
          TidyConfig.fromYaml(loadYaml('test_import_prefixes: [fake_, ""]'));

      expect(
        config.testImportPrefixes,
        ['fake_'],
        reason: 'every file name starts with "", so the entry made every '
            'project import a test double',
      );
      expect(config.issues.single, contains('test_import_prefixes'));

      final schema = jsonDecode(
        File('tidy_imports.schema.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final items = ((schema['properties']
              as Map<String, dynamic>)['test_import_prefixes']
          as Map<String, dynamic>)['items'] as Map<String, dynamic>;
      expect(items['minLength'], 1);
    });

    test(
        'a blank ignored_files, include_files or report_roots entry is '
        'skipped, with an issue (#156)', () {
      final config = TidyConfig.fromYaml(
          loadYaml('ignored_files: [""]\ninclude_files: ["", /tool/]\n'
              'report_roots: ["", /boot]'));

      expect(config.ignoredFiles, isEmpty,
          reason: 'a blank regex matches every path');
      expect(config.includeFiles, ['/tool/']);
      expect(config.reportRoots, ['/boot']);
      expect(config.issues, [
        for (final key in ['ignored_files', 'include_files', 'report_roots'])
          'option `$key` has a blank entry, which matches every file. '
              'Skipping that entry.',
      ]);

      final properties = (jsonDecode(
        File('tidy_imports.schema.json').readAsStringSync(),
      ) as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
      for (final key in ['ignored_files', 'include_files', 'report_roots']) {
        final items = (properties[key] as Map<String, dynamic>)['items']
            as Map<String, dynamic>;
        expect(items['minLength'], 1, reason: key);
      }
    });

    test('reads forbidden_imports rules', () {
      final config = TidyConfig.fromYaml(
        loadYaml('''
forbidden_imports:
  - from: /domain/
    to: /data/
'''),
      );

      expect(config.issues, isEmpty);
      final rule = config.forbiddenImports.single;
      expect(rule.from, '/domain/');
      expect(rule.to, '/data/');
    });

    test('a forbidden_imports entry missing `to` is skipped, with an issue',
        () {
      final config = TidyConfig.fromYaml(
        loadYaml('''
forbidden_imports:
  - from: /domain/
  - nope
  - from: ^/lib/
    to: ^/test/
'''),
      );

      expect(config.forbiddenImports.single.to, '^/test/');
      expect(config.issues, hasLength(2));
      expect(
        config.issues.first,
        allOf(contains('forbidden_imports'), contains('position 1')),
      );
    });

    test('a forbidden_imports rule with a blank from or to is skipped (#203)',
        () {
      final config = TidyConfig.fromYaml(
        loadYaml('''
forbidden_imports:
  - from: ""
    to: ^/lib/src/
  - from: ^/bin/
    to: ""
  - from: /domain/
    to: /data/
'''),
      );

      expect(config.forbiddenImports.single.from, '/domain/',
          reason: 'a blank regex matches every path');
      expect(config.issues, [
        'a `forbidden_imports` entry has a blank `from`, which matches every '
            'file. Skipping the entry at position 1.',
        'a `forbidden_imports` entry has a blank `to`, which matches every '
            'file. Skipping the entry at position 2.',
      ]);

      final rule = (((jsonDecode(
        File('tidy_imports.schema.json').readAsStringSync(),
      ) as Map<String, dynamic>)['properties']
              as Map<String, dynamic>)['forbidden_imports']
          as Map<String, dynamic>)['items'] as Map<String, dynamic>;
      for (final key in ['from', 'to']) {
        final field = (rule['properties'] as Map<String, dynamic>)[key]
            as Map<String, dynamic>;
        expect(field['minLength'], 1, reason: key);
      }
    });

    test('a forbidden_imports rule with a back-reference is skipped', () {
      final config = TidyConfig.fromYaml(
        loadYaml(r'''
forbidden_imports:
  - from: ^/lib/features/(\w+)/
    to: ^/lib/features/(?!\1/)
'''),
      );

      expect(config.forbiddenImports, isEmpty);
      expect(config.issues.single, contains('one rule per feature'));
    });

    test(
        'a named back-reference is skipped too, and the schema refuses both '
        '(#110)', () {
      final config = TidyConfig.fromYaml(
        loadYaml(r'''
forbidden_imports:
  - from: ^/lib/features/(?<f>\w+)/
    to: ^/lib/features/(?!\k<f>/)
'''),
      );

      expect(
        config.forbiddenImports,
        isEmpty,
        reason: r'`to` cannot see the group `from` named, and Dart reads `\k` '
            'there as a plain `k`, so the rule flagged imports inside the '
            'feature it meant to allow',
      );
      expect(config.issues.single, contains('one rule per feature'));

      final schema = jsonDecode(
        File('tidy_imports.schema.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final rule =
          ((schema['properties'] as Map<String, dynamic>)['forbidden_imports']
              as Map<String, dynamic>)['items'] as Map<String, dynamic>;
      for (final key in ['from', 'to']) {
        final not = ((rule['properties'] as Map<String, dynamic>)[key]
            as Map<String, dynamic>)['not'] as Map<String, dynamic>?;
        final refused = RegExp(not?['pattern'] as String? ?? r'$^');
        expect(refused.hasMatch(r'(?!\1/)'), isTrue, reason: key);
        expect(refused.hasMatch(r'(?!\k<f>/)'), isTrue, reason: key);
        expect(refused.hasMatch(r'^/lib/(\w+)/\.dart$'), isFalse, reason: key);
      }
    });

    test('a config file that is not a map at all reports', () {
      final config = TidyConfig.fromStandalone(loadYaml('hello'));

      expect(config.issues.single, contains('map'));
    });
  });
}

/// Every option the reader supports, each with a valid value.
const _everyOption = '''
emojis: false
comments: true
blank_lines: true
sort_pubspec: false
group_project_by_folder: false
group_project_by_folder_depth: 0
separate_relative_imports: true
test_imports: false
test_import_prefixes:
  - fake_
ignored_files:
  - \\.g\\.dart\$
include_files:
  - /apps/
report_roots:
  - /lib/app/bootstrap.dart
ignored_dependencies:
  - flutter_native_splash
feature_depth: 2
shared_folder: lib/core
feature_notes:
  lib/features/cart: Shopping cart, checkout and coupons.
forbidden_imports:
  - from: /domain/
    to: /data/
tiers:
  - name: "Company imports:"
    pattern: "package:acme_"
sort_exports: false
remove_duplicates: false
remove_unused: false
flat: false
relative_imports: false
package_imports: false
rewrite_exports: true
attach_comments: false
''';
