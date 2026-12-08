// Package imports:
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

// Project imports:
import 'package:tidy_imports/src/dependencies.dart';

void main() {
  YamlMap pubspec(String yaml) => loadYaml(yaml) as YamlMap;

  final declared = pubspec('''
name: app
dependencies:
  http: ^1.0.0
  intl: any
  cupertino_icons: ^1.0.0
  flutter:
    sdk: flutter
  collection: any
dev_dependencies:
  test: any
  mocktail: any
  build_runner: any
''');

  group('unused dependencies', () {
    test('a dependency nothing imports is reported', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': ['package:http/http.dart', 'package:intl/intl.dart'],
        },
      );

      expect(audit.unused, ['collection']);
    });

    test('an import from a test still counts as use', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': ['package:http/http.dart', 'package:intl/intl.dart'],
          'test/a_test.dart': ['package:collection/collection.dart'],
        },
      );

      expect(audit.unused, isEmpty);
    });

    test('an export and a conditional target count as use', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          // directiveUris hands over every target of a conditional import.
          'lib/a.dart': [
            'package:http/http.dart',
            'package:intl/intl.dart',
            'package:collection/collection.dart',
          ],
        },
      );

      expect(audit.unused, isEmpty);
    });

    test('sdk packages and cupertino_icons are never reported', () {
      final audit = auditDependencies(declared, directivesByFile: const {});

      expect(audit.unused, isNot(contains('flutter')));
      expect(audit.unused, isNot(contains('cupertino_icons')));
      expect(audit.unused, ['collection', 'http', 'intl']);
    });

    test('ignored dependencies are never reported', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: const {},
        ignored: ['http', 'intl'],
      );

      expect(audit.unused, ['collection']);
    });

    test('a sub-package using a dependency does not use it for the root', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'packages/core/lib/x.dart': ['package:http/http.dart'],
          'example/main.dart': ['package:intl/intl.dart'],
        },
        otherPackages: ['packages/core', 'example'],
      );

      expect(audit.unused, containsAll(['http', 'intl']));
    });

    test('intl is not unused when flutter gen-l10n writes the code using it',
        () {
      final audit = auditDependencies(
        pubspec('''
name: app
dependencies:
  intl: any
flutter:
  generate: true
'''),
        directivesByFile: const {},
      );

      expect(
        audit.unused,
        isEmpty,
        reason: 'the generated localizations import intl from .dart_tool/, '
            'which no scan of the project sees',
      );
    });

    test('a pubspec without sections has nothing to report', () {
      final audit = auditDependencies(
        pubspec('name: app'),
        directivesByFile: {
          'lib/a.dart': ['package:http/http.dart'],
        },
      );

      expect(audit.unused, isEmpty);
      expect(audit.devOnly, isEmpty);
      expect(audit.findings, 0);
    });
  });

  group('dev-only imports', () {
    test('a dev dependency imported under lib/ is reported with its files', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/testing/b.dart': ['package:mocktail/mocktail.dart'],
          'lib/testing/a.dart': ['package:mocktail/mocktail.dart'],
          'bin/tool.dart': ['package:mocktail/mocktail.dart'],
        },
      );

      expect(audit.devOnly, {
        'mocktail': [
          'bin/tool.dart',
          'lib/testing/a.dart',
          'lib/testing/b.dart',
        ],
      });
    });

    test('a build hook runs for consumers, so it ships like lib/', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'hook/build.dart': ['package:build_runner/build_runner.dart'],
        },
      );

      expect(audit.devOnly.keys, ['build_runner']);
    });

    test("an app's bin/ and hook/ ship to nobody; its lib/ still counts (#335)",
        () {
      final audit = auditDependencies(
        pubspec('''
name: app
publish_to: none
dev_dependencies:
  args: any
  build_runner: any
  mocktail: any
'''),
        directivesByFile: {
          'bin/seed.dart': ['package:args/args.dart'],
          'hook/build.dart': ['package:build_runner/build_runner.dart'],
          // A Flutter release build leaves dev-dependency plugins out.
          'lib/home.dart': ['package:mocktail/mocktail.dart'],
        },
      );

      expect(audit.devOnly, {
        'mocktail': ['lib/home.dart'],
      });
    });

    test('a dev dependency imported from test/ is where it belongs', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'test/a_test.dart': [
            'package:test/test.dart',
            'package:mocktail/mocktail.dart',
          ],
          'tool/gen.dart': ['package:build_runner/build_runner.dart'],
        },
      );

      expect(audit.devOnly, isEmpty);
    });

    test('a package in both sections is a real dependency', () {
      final audit = auditDependencies(
        pubspec('''
name: app
dependencies:
  meta: any
dev_dependencies:
  meta: any
'''),
        directivesByFile: {
          'lib/a.dart': ['package:meta/meta.dart'],
        },
      );

      expect(audit.devOnly, isEmpty);
    });

    test('the package itself and undeclared packages are left alone', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': [
            'package:app/src/b.dart',
            'package:undeclared/x.dart',
            'dart:io',
            'b.dart',
          ],
        },
      );

      expect(audit.devOnly, isEmpty);
    });

    test('findings count each dev-only package once, and no unused one', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': ['package:mocktail/mocktail.dart'],
          'lib/b.dart': ['package:mocktail/mocktail.dart'],
        },
      );

      expect(audit.unused, hasLength(3));
      expect(
        audit.findings,
        1,
        reason: 'an unused dependency is a warning: a font or a plugin is used '
            'without an import, so failing a build on it would cry wolf',
      );
    });

    test('toJson names the package and its files', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': ['package:mocktail/mocktail.dart'],
        },
      );

      expect(audit.toJson()['devOnly'], [
        {
          'package': 'mocktail',
          'files': ['lib/a.dart'],
        },
      ]);
    });
  });

  group('test-only dependencies', () {
    test('a dependency only tests and tools import is reported with its files',
        () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': ['package:intl/intl.dart'],
          'tool/gen.dart': ['package:http/http.dart'],
          'test/b_test.dart': ['package:http/http.dart'],
          'test/a_test.dart': ['package:collection/collection.dart'],
          'example/main.dart': ['package:http/http.dart'],
          'benchmark/run.dart': ['package:collection/collection.dart'],
        },
      );

      expect(audit.testOnly, {
        'collection': ['benchmark/run.dart', 'test/a_test.dart'],
        'http': ['example/main.dart', 'test/b_test.dart', 'tool/gen.dart'],
      });
      expect(audit.unused, isEmpty);
    });

    test('a dependency lib/, bin/ or hook/ also imports is not test-only', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/a.dart': ['package:http/http.dart'],
          'bin/b.dart': ['package:intl/intl.dart'],
          'hook/build.dart': ['package:collection/collection.dart'],
          'test/a_test.dart': [
            'package:http/http.dart',
            'package:intl/intl.dart',
            'package:collection/collection.dart',
          ],
        },
      );

      expect(audit.testOnly, isEmpty);
    });

    test('a dependency nothing imports is unused, not test-only', () {
      final audit = auditDependencies(declared, directivesByFile: const {});

      expect(audit.testOnly, isEmpty);
      expect(audit.unused, ['collection', 'http', 'intl']);
    });

    test('an app is skipped: nobody depends on it', () {
      final audit = auditDependencies(
        pubspec('''
name: app
publish_to: none
dependencies:
  http: any
'''),
        directivesByFile: {
          'test/a_test.dart': ['package:http/http.dart'],
        },
      );

      expect(audit.testOnly, isEmpty);
    });

    test('an app with lib/main.dart and no publish_to is skipped', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'lib/main.dart': const [],
          'test/a_test.dart': ['package:http/http.dart'],
        },
      );

      expect(audit.testOnly, isEmpty);
    });

    test("a web app's runtime dependency is not test-only (#86)", () {
      final audit = auditDependencies(
        pubspec('''
name: app
dependencies:
  web: ^1.0.0
dev_dependencies:
  build_runner: any
'''),
        directivesByFile: {
          'web/main.dart': ['package:web/web.dart'],
        },
      );

      expect(audit.testOnly, isEmpty);
      expect(audit.unused, isEmpty);
    });

    test('integration_test/ is a test folder; a top-level src/ is not', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'integration_test/app_test.dart': ['package:http/http.dart'],
          'src/a.dart': ['package:intl/intl.dart'],
          'test/a_test.dart': ['package:intl/intl.dart'],
        },
      );

      expect(audit.testOnly, {
        'http': ['integration_test/app_test.dart'],
      });
    });

    test('sdk packages, cupertino_icons and ignored dependencies are exempt',
        () {
      final audit = auditDependencies(
        pubspec('''
name: app
dependencies:
  flutter_test:
    sdk: flutter
  cupertino_icons: any
  http: any
  intl: any
'''),
        directivesByFile: {
          'test/a_test.dart': [
            'package:flutter_test/flutter_test.dart',
            'package:cupertino_icons/cupertino_icons.dart',
            'package:http/http.dart',
            'package:intl/intl.dart',
          ],
        },
        ignored: ['http'],
      );

      expect(audit.testOnly.keys, ['intl']);
    });

    test('a dev dependency imported from test/ is not test-only', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'test/a_test.dart': ['package:mocktail/mocktail.dart'],
        },
      );

      expect(audit.testOnly, isEmpty);
    });

    test('a test-only dependency is a warning, not a finding', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'test/a_test.dart': ['package:http/http.dart'],
        },
      );

      expect(audit.testOnly.keys, ['http']);
      expect(audit.findings, 0);
    });

    test('toJson names the package and its files', () {
      final audit = auditDependencies(
        declared,
        directivesByFile: {
          'test/a_test.dart': ['package:http/http.dart'],
        },
      );

      expect(audit.toJson()['testOnly'], [
        {
          'package': 'http',
          'files': ['test/a_test.dart'],
        },
      ]);
      expect(
        const DependencyAudit([], {}).toJson()['testOnly'],
        isEmpty,
        reason: 'the constructor keeps its two-argument form',
      );
    });
  });
}
