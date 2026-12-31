// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/context.dart';
import 'package:tidy_imports/src/graph.dart';

void main() {
  group('importContext (#311)', () {
    List<String> ranked(Map<String, Set<String>> edges, String path,
            {int featureDepth = 1}) =>
        [
          for (final file in importContext(ImportGraph(edges), path,
              isTest: (file) => file.endsWith('_test.dart'),
              featureDepth: featureDepth))
            '${file.reason} ${file.depth} ${file.path}',
        ];

    test('imports, importers, tests by distance, then two steps out', () {
      expect(
          ranked({
            'lib/auth/user.dart': {'lib/core/id.dart'},
            'lib/core/id.dart': {'lib/core/hash.dart'},
            'lib/core/hash.dart': {'lib/core/far.dart'},
            'lib/core/far.dart': {},
            // Its own feature first, though its path sorts last.
            'lib/auth/z.dart': {'lib/auth/user.dart'},
            'lib/app.dart': {'lib/auth/user.dart'},
            'lib/main.dart': {'lib/app.dart'},
            'lib/farther.dart': {'lib/main.dart'},
            'test/a_far_test.dart': {'lib/farther.dart'},
            'test/user_test.dart': {'lib/auth/user.dart'},
          }, 'lib/auth/user.dart'),
          [
            'imports 1 lib/core/id.dart',
            'imported by 1 lib/auth/z.dart',
            'imported by 1 lib/app.dart',
            'test 1 test/user_test.dart',
            'test 4 test/a_far_test.dart',
            'imports 2 lib/core/hash.dart',
            'imported by 2 lib/main.dart',
          ]);
    });

    test('featureDepth says which importers are its own', () {
      final edges = {
        'lib/features/auth/user.dart': <String>{},
        'lib/features/auth/z.dart': {'lib/features/auth/user.dart'},
        'lib/features/account/a.dart': {'lib/features/auth/user.dart'},
      };
      expect(ranked(edges, 'lib/features/auth/user.dart').first,
          'imported by 1 lib/features/account/a.dart');
      expect(
          ranked(edges, 'lib/features/auth/user.dart', featureDepth: 2).first,
          'imported by 1 lib/features/auth/z.dart');
    });

    test('a file of its cycle is listed once, as an import', () {
      expect(
          ranked({
            'lib/a.dart': {'lib/b.dart'},
            'lib/b.dart': {'lib/a.dart'},
          }, 'lib/a.dart'),
          ['imports 1 lib/b.dart']);
    });
  });

  group('changedWith (#401)', () {
    /// What git prints for commits that change these files.
    String log(List<List<String>> commits) => [
          for (final names in commits)
            '\x00\x00\n${names.map((name) => '$name\x00').join()}',
        ].join();

    List<String> together(String log, {String prefix = ''}) => [
          for (final file in changedWith(log, 'a', prefix: prefix).files)
            '${file.together} ${file.path}',
        ];

    test('twice or more, and in 30% of the commits, the most often first', () {
      expect(
          together(log([
            ['a', 'b', 'c', 'd'],
            ['a', 'b', 'c'],
            ['a', 'c'],
            for (var i = 0; i < 3; i++) ['a'],
          ])),
          ['3 c', '2 b']);
      // 2 of 7 is under 30%.
      expect(
          together(log([
            ['a', 'b'],
            ['a', 'b'],
            for (var i = 0; i < 5; i++) ['a'],
          ])),
          isEmpty);
    });

    test('a commit of 50 files counts, one of 51 is skipped', () {
      List<String> commit(int files) =>
          ['a', for (var i = 1; i < files; i++) 'f$i'];
      final read = changedWith(log([commit(50), commit(51), commit(2)]), 'a');
      expect((read.commits, read.skipped), (2, 1));
      expect(read.files, [(path: 'f1', together: 2)]);
    });

    test('names outside the project count toward the size alone', () {
      final commit = ['app/a', 'app/b', 'CHANGELOG.md'];
      expect(together(log([commit, commit]), prefix: 'app/'), ['2 b']);
      final bulk = ['app/a', for (var i = 0; i < 50; i++) 'docs/$i'];
      expect(changedWith(log([bulk]), 'a', prefix: 'app/').skipped, 1);
    });

    test('no log is no commit', () {
      final read = changedWith('', 'a');
      expect((read.commits, read.skipped, read.files.length), (0, 0, 0));
    });
  });
}
