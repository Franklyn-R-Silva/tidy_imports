// Dart imports:
import 'dart:convert';
import 'dart:math';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/sort.dart';

void main() {
  group('multi-line directives', () {
    test('a wrapped import keeps its group and sorts by uri', () {
      final lines = [
        "import 'package:flutter/material.dart';",
        "import 'package:collection/collection.dart'",
        '    show IterableExtension, ListEquality;',
        "import 'dart:math';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.updated, isTrue);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:math';

// Flutter imports:
import 'package:flutter/material.dart';

// Package imports:
import 'package:collection/collection.dart'
    show IterableExtension, ListEquality;

void main() {}
''',
      );
    });

    test('a directive wrapped over four lines stays intact', () {
      final lines = [
        "import 'package:collection/collection.dart'",
        '    show',
        '        IterableExtension,',
        '        ListEquality;',
        "import 'dart:math';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:math';

// Package imports:
import 'package:collection/collection.dart'
    show
        IterableExtension,
        ListEquality;

void main() {}
''',
      );
    });

    test('sorts a wrapped import by uri among its group peers', () {
      final lines = [
        "import 'package:provider/provider.dart';",
        "import 'package:collection/collection.dart'",
        '    show IterableExtension;',
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Package imports:
import 'package:collection/collection.dart'
    show IterableExtension;
import 'package:http/http.dart';
import 'package:provider/provider.dart';

void main() {}
''',
      );
    });

    test('a directive whose keyword ends the line is sorted like any other',
        () {
      final lines = [
        'import',
        "    'package:demo/b.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import
    'package:demo/b.dart';

void main() {}
''',
        reason: 'legal Dart, and directiveUris already read it — the sorter '
            'matched `import ` with a trailing space, so the directive slid '
            'out of the block instead',
      );
    });

    test('re-running a file with a wrapped import makes no change', () {
      const sorted = '''
// Dart imports:
import 'dart:math';

// Flutter imports:
import 'package:flutter/material.dart';

// Package imports:
import 'package:collection/collection.dart'
    show IterableExtension, ListEquality;

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo');

      expect(result.updated, isFalse);
    });
  });

  group('conditional imports', () {
    test('a conditional import is sorted by its first uri', () {
      final lines = [
        "import 'package:demo/app.dart';",
        "import 'stub.dart'",
        "    if (dart.library.io) 'io_impl.dart'",
        "    if (dart.library.html) 'html_impl.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.updated, isTrue);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/app.dart';

import 'stub.dart'
    if (dart.library.io) 'io_impl.dart'
    if (dart.library.html) 'html_impl.dart';

void main() {}
''',
      );
    });

    test('sorts among relative peers by the first uri', () {
      final lines = [
        "import 'zebra.dart';",
        "import 'stub.dart'",
        "    if (dart.library.io) 'io_impl.dart';",
        "import 'alpha.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'alpha.dart';
import 'stub.dart'
    if (dart.library.io) 'io_impl.dart';
import 'zebra.dart';

void main() {}
''',
      );
    });

    test('classifies by the first uri, not by a conditional one', () {
      final lines = [
        "import 'stub_platform.dart'",
        "    if (dart.library.io) 'package:demo/io_platform.dart';",
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Package imports:
import 'package:http/http.dart';

// Project imports:
import 'stub_platform.dart'
    if (dart.library.io) 'package:demo/io_platform.dart';

void main() {}
''',
      );
    });

    test('re-running a file with a conditional import makes no change', () {
      const sorted = '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/app.dart';

import 'stub.dart'
    if (dart.library.io) 'io_impl.dart'
    if (dart.library.html) 'html_impl.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo');

      expect(result.updated, isFalse);
    });
  });

  group('trailing line comments', () {
    test('keeps a trailing comment glued to its import', () {
      final lines = [
        "import 'package:demo/x.dart'; // motivo",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.updated, isTrue);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/x.dart'; // motivo

void main() {}
''',
      );
    });

    test('classifies by the uri, not by "dart:" inside the comment', () {
      final lines = [
        "import 'package:http/http.dart'; // wraps dart:io sockets",
        "import 'package:demo/app.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Package imports:
import 'package:http/http.dart'; // wraps dart:io sockets

// Project imports:
import 'package:demo/app.dart';

void main() {}
''',
      );
    });

    test('sorts by the uri, not by a quoted path inside the comment', () {
      final lines = [
        "import 'package:demo/x.dart'; // veja 'outro.dart'",
        "import 'package:demo/b.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/b.dart';
import 'package:demo/x.dart'; // veja 'outro.dart'

void main() {}
''',
      );
    });

    test('re-running a file with trailing comments makes no change', () {
      const sorted = '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/x.dart'; // motivo

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo');

      expect(result.updated, isFalse);
    });
  });

  group('block comments inside a directive', () {
    test('a block comment after the semicolon keeps it a directive', () {
      // The terminator test looked at the last character of the line, which
      // here is `/`: the import never ended, and slid out of the block.
      final result = sortImports([
        "import 'package:demo/z.dart'; /* why z */",
        "import 'dart:io';",
        '',
        'void main() {}',
      ], 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart'; /* why z */

void main() {}
''',
      );
    });

    test('a block comment still open at the semicolon travels whole', () {
      final result = sortImports([
        "import 'package:demo/z.dart'; /* a note",
        '   that goes on */',
        "import 'dart:io';",
        '',
        'void main() {}',
      ], 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart'; /* a note
   that goes on */

void main() {}
''',
        reason: 'leaving the tail behind would turn `that goes on */` into '
            'code',
      );
    });

    test('a path quoted in a block comment is not rewritten', () {
      final result = sortImports(
          ["import 'b.dart' /* was 'gone.dart' */;", '', 'void main() {}'],
          'demo',
          options: SortOptions(noComments: true, packageImports: true),
          libRelativePath: 'a.dart');

      expect(
        result.sortedFile,
        startsWith("import 'package:demo/b.dart' /* was 'gone.dart' */;"),
      );
    });

    test('a path quoted in a block comment is not a graph edge', () {
      expect(
        directiveUris([
          "import 'a.dart' /* was 'b.dart' */;",
          "import 'c.dart' /* see",
          "    'd.dart' */ show C;",
        ]),
        ['a.dart', 'c.dart'],
      );
    });

    test('an apostrophe inside a double-quoted uri is part of it', () {
      expect(directiveUris(['import "it\'s.dart";']), ["it's.dart"]);

      final result = sortImports([
        'import "it\'s.dart";',
        "import 'b.dart';",
        '',
        'void main() {}'
      ], 'demo', options: SortOptions(noComments: true));
      expect(
        result.sortedFile,
        startsWith('import \'b.dart\';\nimport "it\'s.dart";\n'),
        reason: "sorted by it's.dart, not by a truncated `it`",
      );
    });

    test('a directive with no space before its quote is sorted (#345)', () {
      final result = sortImports([
        "import 'package:z/z.dart';",
        "import'dart:io';",
        'import"package:a/a.dart";',
        '',
        'void main() {}',
      ], 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import'dart:io';

// Package imports:
import"package:a/a.dart";
import 'package:z/z.dart';

void main() {}
''',
      );
    });
  });

  group('leading // ignore: pragmas', () {
    test('an // ignore: pragma travels with its import', () {
      final lines = [
        "import 'package:demo/app.dart';",
        '// ignore: implementation_imports',
        "import 'package:foo/src/internal.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.updated, isTrue);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Package imports:
// ignore: implementation_imports
import 'package:foo/src/internal.dart';

// Project imports:
import 'package:demo/app.dart';

void main() {}
''',
      );
    });

    test('an // ignore_for_file: pragma stays above the import block', () {
      final lines = [
        '// ignore_for_file: implementation_imports',
        "import 'package:foo/src/internal.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// ignore_for_file: implementation_imports

// Dart imports:
import 'dart:io';

// Package imports:
import 'package:foo/src/internal.dart';

void main() {}
''',
      );
    });

    test('//  ignore: and /// ignore: travel with their import (#334)', () {
      final result = sortImports([
        "import 'dart:io';",
        '//  ignore: deprecated_member_use',
        "import 'package:x/x.dart';",
        '/// ignore: unused_import',
        "import 'package:b/b.dart';",
        "import 'package:a/a.dart';",
        '',
        'void main() {}',
      ], 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Package imports:
import 'package:a/a.dart';
/// ignore: unused_import
import 'package:b/b.dart';
//  ignore: deprecated_member_use
import 'package:x/x.dart';

void main() {}
''',
      );
    });

    test('//  ignore_for_file: between imports goes above them (#334)', () {
      for (final attach in [false, true]) {
        final result = sortImports([
          "import 'package:b/b.dart';",
          '//  ignore_for_file: unused_import',
          "import 'dart:io';",
          '',
          'class Api {}',
        ], 'demo', options: SortOptions(attachComments: attach));

        expect(
          result.sortedFile,
          '//  ignore_for_file: unused_import\n\n'
          "// Dart imports:\nimport 'dart:io';\n\n"
          "// Package imports:\nimport 'package:b/b.dart';\n\n"
          'class Api {}\n',
          reason: 'attach $attach',
        );
      }
    });

    test('a plain comment above an import does not travel with it', () {
      final lines = [
        '// explicação qualquer',
        "import 'package:foo/bar.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// explicação qualquer

// Dart imports:
import 'dart:io';

// Package imports:
import 'package:foo/bar.dart';

void main() {}
''',
      );
    });

    test('a note above an import is left behind by default', () {
      final lines = [
        "import 'dart:async';",
        '',
        '// Package imports:',
        '// por que este import existe',
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        contains("import 'package:http/http.dart';\n"
            '\n'
            '// por que este import existe'),
        reason: 'the comment ends up below the block unless asked otherwise',
      );
      expect(
        result.sortedFile.split('// Package imports:').length - 1,
        1,
        reason: 'and the header above it is not left behind with it. A second '
            'copy below the block used to be exactly what happened',
      );
    });

    test('--attach-comments is linear in a run of comment lines (#162)', () {
      final lines = [
        "import 'package:b/b.dart';",
        "import 'dart:io';",
        '',
        for (var i = 1; i <= 20000; i++) '// old line $i',
        'void main() {}',
      ];
      final watch = Stopwatch()..start();

      final result = sortImports(lines, 'demo',
          options: SortOptions(attachComments: true));

      // About 60 ms; the quadratic walk took 19 s on the same machine.
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(
          result.sortedFile, endsWith('// old line 20000\nvoid main() {}\n'));
    });

    test('--attach-comments keeps a note with its import', () {
      final lines = [
        "import 'dart:async';",
        '',
        '// Package imports:',
        '// por que este import existe',
        '// e a segunda linha',
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(attachComments: true));

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:async';

// Package imports:
// por que este import existe
// e a segunda linha
import 'package:http/http.dart';

void main() {}
''',
      );
    });

    test('the note above the first import stays a file header', () {
      final lines = [
        '// Copyright 2026.',
        "import 'package:http/http.dart';",
        "import 'dart:async';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(attachComments: true));

      expect(result.sortedFile, startsWith('// Copyright 2026.\n\n// Dart'));
    });

    for (final doc in [
      '/// Documenta a declaração abaixo.',
      '/** Documenta a declaração abaixo. */',
    ]) {
      test('a doc comment is never attached: $doc', () {
        final lines = [
          "import 'dart:async';",
          '',
          doc,
          "import 'package:http/http.dart';",
          '',
          'void main() {}',
        ];

        final result = sortImports(lines, 'demo',
            options: SortOptions(attachComments: true));

        expect(
          result.sortedFile,
          isNot(contains("$doc\nimport 'package:http/http.dart';")),
        );
      });
    }

    test('a note above a group header does not take the header along (#115)',
        () {
      final lines = [
        "import 'dart:io';",
        '',
        '// TODO: drop b.dart',
        '// Project imports:',
        "import 'b.dart';",
        "import 'a.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(attachComments: true));

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'a.dart';
import 'b.dart';

// TODO: drop b.dart

void main() {}
''',
        reason: 'the header was attached to b.dart as part of the note and '
            'written a second time in the middle of the group',
      );
    });

    test('re-running an attached file makes no change', () {
      const sorted = '''
// Dart imports:
import 'dart:async';

// Package imports:
// por que este import existe
import 'package:http/http.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(attachComments: true));

      expect(result.updated, isFalse);
    });

    test('turning --attach-comments back off does not duplicate the header',
        () {
      final attached = [
        '// Dart imports:',
        "import 'dart:async';",
        '',
        '// Package imports:',
        '// http client',
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(attached, 'demo');

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:async';

// Package imports:
import 'package:http/http.dart';

// http client

void main() {}
''',
        reason: 'the note falling below the block is what the option being '
            'off means. What must not happen is the header staying behind as '
            'body text while a second copy is written above the import',
      );
      expect(
        result.sortedFile.split('// Package imports:').length - 1,
        1,
        reason: 'one header, not two',
      );
    });

    test('the block a toggled run leaves behind is not a corrupt fixed point',
        () {
      final attached = [
        '// Dart imports:',
        "import 'dart:async';",
        '',
        '// Package imports:',
        '// http client',
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final once = sortImports(attached, 'demo');
      final twice =
          sortImports(const LineSplitter().convert(once.sortedFile), 'demo');

      expect(
        twice.updated,
        isFalse,
        reason: 'the duplicated header used to read as already sorted, so '
            'nothing ever repaired the file',
      );
    });

    test('re-running a file with an // ignore: pragma makes no change', () {
      const sorted = '''
// Dart imports:
import 'dart:io';

// Package imports:
// ignore: implementation_imports
import 'package:foo/src/internal.dart';

// Project imports:
import 'package:demo/app.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo');

      expect(result.updated, isFalse);
    });
  });

  group('comments and string literals', () {
    test('an import inside a block comment stays commented out', () {
      final lines = [
        "import 'package:demo/b.dart';",
        '',
        '/*',
        "import 'package:demo/disabled.dart';",
        '*/',
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/b.dart';

/*
import 'package:demo/disabled.dart';
*/

void main() {}
''',
      );
    });

    test('block comments nest, so the inner close does not reopen code', () {
      final lines = [
        "import 'package:demo/b.dart';",
        '',
        '/* outer',
        '/* inner */',
        "import 'package:demo/still_disabled.dart';",
        '*/',
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        contains(
            "/* outer\n/* inner */\nimport 'package:demo/still_disabled.dart';\n*/"),
      );
    });

    test('a group header inside a block comment is not stripped', () {
      final lines = [
        "import 'package:demo/b.dart';",
        '',
        '/*',
        '// Project imports:',
        "import 'package:demo/disabled.dart';",
        '*/',
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.sortedFile, contains('/*\n// Project imports:\n'));
    });

    test('an import inside a raw triple-quoted string is left alone', () {
      // Built from a constant instead of written inline: a literal triple
      // quote inside a triple-quoted fixture has to be escaped, and the escape
      // is easy to break.
      const tq = "'''";
      final lines = [
        "import 'package:demo/b.dart';",
        '',
        'void main() {',
        '  const sql = r$tq',
        "import 'package:demo/inside_string.dart';",
        '$tq;',
        '  print(sql);',
        '}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        contains(
          "  const sql = r$tq\nimport 'package:demo/inside_string.dart';\n$tq;",
        ),
        reason: 'the import inside the string must not move',
      );
      expect(
        result.sortedFile,
        isNot(contains("import 'package:demo/inside_string.dart';\n\n")),
        reason: 'and must not be hoisted into the sorted block',
      );
    });

    test('an import in a string nested in a template stays there (#161)', () {
      const tq = "'''";
      final template = [
        'String header(List<String> uris) => $tq',
        '// Generated.',
        r"${uris.map((uri) => '''",
        r"import '$uri';",
        "$tq).join()}",
        '$tq;',
        r"final raw = r'${';",
        r"final braces = '${{'a': '}'}['a']}';",
      ];
      final lines = [
        "import 'package:b/b.dart';",
        "import 'dart:io';",
        '',
        ...template,
      ];

      final result = sortImports(lines, 'demo');

      expect(result.sortedFile, endsWith('\n${template.join('\n')}\n'));
      expect(result.sortedFile, isNot(contains(r"// Project imports:")));
      expect(directiveUris(lines), ['package:b/b.dart', 'dart:io']);
    });

    test('blank lines between imports do not pile up under a comment (#165)',
        () {
      final result = sortImports([
        "import 'package:b/b.dart';",
        '// TODO: drop b',
        '',
        "import 'dart:io';",
        '',
        "import 'a.dart';",
        '',
        'void main() {}',
      ], 'demo');

      expect(
          result.sortedFile,
          endsWith("import 'a.dart';\n\n"
              '// TODO: drop b\n\nvoid main() {}\n'));
    });

    test('ignore_for_file and a doc comment between imports go above (#164)',
        () {
      for (final (above, attach) in [
        (['// ignore_for_file: unused_import'], true),
        (['// ignore_for_file: unused_import'], false),
        (['/// Talks to the platform.'], false),
        (['/**', ' * Talks to the platform.', ' */'], true),
      ]) {
        final lines = [
          "import 'package:b/b.dart';",
          ...above,
          "import 'dart:io';",
          '',
          'class Api {}',
        ];
        final result = sortImports(lines, 'demo',
            options: SortOptions(attachComments: attach));

        expect(
          result.sortedFile,
          '${above.join('\n')}\n\n'
          "// Dart imports:\nimport 'dart:io';\n\n"
          "// Package imports:\nimport 'package:b/b.dart';\n\n"
          'class Api {}\n',
          reason: '$above, attach $attach',
        );
        expect(
          sortImports(result.sortedFile.split('\n')..removeLast(), 'demo',
                  options: SortOptions(attachComments: attach))
              .updated,
          isFalse,
          reason: 'settles in one run',
        );
      }

      final code = sortImports([
        "import 'package:b/b.dart';",
        '/// Documents f.',
        'void f() {} /* why */',
        "import 'dart:io';",
      ], 'demo');
      expect(code.sortedFile,
          endsWith('/// Documents f.\nvoid f() {} /* why */\n'));
    });

    test('several file comments between imports go above, in order (#193)', () {
      for (final above in [
        ['// ignore_for_file: a', '// ignore_for_file: b'],
        ['/// One.', '/// Two.', ''],
        ['/// One.', '', '/**', ' * Two.', ' */', '// ignore_for_file: c'],
      ]) {
        final result = sortImports([
          "import 'package:b/b.dart';",
          ...above,
          "import 'dart:io';",
          '',
          'class Api {}',
        ], 'demo');

        expect(
          result.sortedFile,
          '${above.where((line) => line.isNotEmpty).join('\n')}\n\n'
          "// Dart imports:\nimport 'dart:io';\n\n"
          "// Package imports:\nimport 'package:b/b.dart';\n\n"
          'class Api {}\n',
          reason: '$above',
        );
      }
    });

    test('a file comment above a plain one between imports goes above (#210)',
        () {
      for (final (above, below) in [
        (['/// Docs the next thing.'], ['// TODO: drop b.']),
        (['// ignore_for_file: x'], ['// a note']),
        (['/// One.', '/** Two. */'], ['/* note */', '// note']),
      ]) {
        final result = sortImports([
          "import 'package:b/b.dart';",
          above.first,
          below.first,
          ...above.skip(1),
          ...below.skip(1),
          "import 'dart:io';",
          '',
          'class A {}',
        ], 'demo');

        expect(
          result.sortedFile,
          '${above.join('\n')}\n\n'
          "// Dart imports:\nimport 'dart:io';\n\n"
          "// Package imports:\nimport 'package:b/b.dart';\n\n"
          '${below.join('\n')}\n\nclass A {}\n',
          reason: '$above $below',
        );
      }

      // Past a plain comment, not past code: in a file that does not compile
      // yet, a doc comment above a declaration between imports is its own.
      expect(
        sortImports([
          "import 'package:b/b.dart';",
          '/// Docs f.',
          'void f() {}',
          '// a note',
          "import 'dart:io';",
        ], 'demo')
            .sortedFile,
        contains('/// Docs f.\nvoid f() {}\n'),
      );
    });

    test('a /* */ between imports is never cut at a doc-like line (#208)', () {
      for (final comment in [
        ['/* Back when we used x:', '// ignore_for_file: y */'],
        ['/*', "import 'package:old/old.dart';", '/// Old docs.', '*/'],
        ['/* a', '/** b */', '*/'],
      ]) {
        final result = sortImports([
          "import 'package:b/b.dart';",
          ...comment,
          "import 'dart:io';",
          '',
          'void main() {}',
        ], 'demo');

        expect(
          result.sortedFile,
          "// Dart imports:\nimport 'dart:io';\n\n"
          "// Package imports:\nimport 'package:b/b.dart';\n\n"
          '${comment.join('\n')}\n\nvoid main() {}\n',
          reason: '$comment',
        );
      }
    });

    test('a /** */ doc between imports goes above whole (#208)', () {
      final result = sortImports([
        "import 'package:b/b.dart';",
        '/**',
        '  Not every line starts with a star.',
        ' */',
        "import 'dart:io';",
        '',
        'void main() {}',
      ], 'demo');

      expect(
        result.sortedFile,
        '/**\n  Not every line starts with a star.\n */\n\n'
        "// Dart imports:\nimport 'dart:io';\n\n"
        "// Package imports:\nimport 'package:b/b.dart';\n\n"
        'void main() {}\n',
      );
    });

    test('a // comment never opens a block comment', () {
      final lines = [
        '// mind the /* in this sentence',
        "import 'package:demo/z.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
// mind the /* in this sentence

// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('a /* */ in a string does not swallow the rest of the file', () {
      final lines = [
        "import 'package:demo/z.dart';",
        "import 'dart:io';",
        '',
        'void main() {',
        "  print('a /* b');",
        '}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        startsWith("// Dart imports:\nimport 'dart:io';"),
      );
    });

    test('directives after a closed block comment are still sorted', () {
      final lines = [
        '/* header',
        '   spanning lines */',
        "import 'package:demo/z.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(
        result.sortedFile,
        '''
/* header
   spanning lines */

// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
      );
    });
  });

  group('sort exports (--sort-exports)', () {
    test('is off by default', () {
      final lines = [
        '// Project imports:',
        "import 'package:demo/app.dart';",
        '',
        "export 'package:demo/z.dart';",
        "export 'package:demo/a.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.updated, isFalse);
      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/app.dart';

export 'package:demo/z.dart';
export 'package:demo/a.dart';

void main() {}
''',
      );
    });

    test('sorts a barrel file of exports only', () {
      final lines = [
        "export 'package:demo/app.dart';",
        "export 'package:http/http.dart';",
        "export 'dart:async';",
        "export 'package:flutter/material.dart';",
        "export 'helpers.dart';",
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(sortExports: true));

      expect(result.updated, isTrue);
      expect(
        result.sortedFile,
        '''
// Dart exports:
export 'dart:async';

// Flutter exports:
export 'package:flutter/material.dart';

// Package exports:
export 'package:http/http.dart';

// Project exports:
export 'package:demo/app.dart';

export 'helpers.dart';
''',
      );
    });

    test('writes the export block after the import block', () {
      final lines = [
        "import 'package:demo/app.dart';",
        "export 'package:demo/z.dart';",
        "import 'dart:io';",
        "export 'package:demo/a.dart';",
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(sortExports: true));

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/app.dart';

// Project exports:
export 'package:demo/a.dart';
export 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('sorts a wrapped export', () {
      final lines = [
        "export 'package:demo/z.dart';",
        "export 'package:demo/a.dart'",
        '    show Foo;',
        '',
        'void main() {}',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(sortExports: true));

      expect(
        result.sortedFile,
        '''
// Project exports:
export 'package:demo/a.dart'
    show Foo;
export 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('writes the emoji labels when emojis are on', () {
      final lines = [
        "export 'package:demo/a.dart';",
        "export 'dart:async';",
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(emojis: true, sortExports: true));

      expect(
        result.sortedFile,
        '''
// 🎯 Dart exports:
export 'dart:async';

// 🌎 Project exports:
export 'package:demo/a.dart';
''',
      );
    });

    test('drops the labels but keeps the order when comments are off', () {
      final lines = [
        "export 'package:demo/z.dart';",
        "export 'dart:async';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, sortExports: true));

      expect(
        result.sortedFile,
        '''
export 'dart:async';

export 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('re-running a sorted import + export file makes no change', () {
      const sorted = '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/app.dart';

// Project exports:
export 'package:demo/a.dart';
export 'package:demo/z.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(sortExports: true));

      expect(result.updated, isFalse);
    });

    test('leaves no blank line below the last export (issue #6)', () {
      final lines = ["export 'a.dart';"];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, sortExports: true));

      expect(result.sortedFile, "export 'a.dart';\n");
    });

    test('drops the blank line an earlier run left below the last export', () {
      final lines = [
        '// Project exports:',
        "export 'a.dart';",
        '',
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(sortExports: true));

      expect(
        result.sortedFile,
        '''
// Project exports:
export 'a.dart';
''',
      );
    });

    test('re-running a barrel file of exports only makes no change', () {
      final lines = [
        '// Dart exports:',
        "export 'dart:async';",
        '',
        '// Project exports:',
        "export 'package:demo/app.dart';",
        '',
        "export 'helpers.dart';",
      ];

      final result =
          sortImports(lines, 'demo', options: SortOptions(sortExports: true));

      expect(result.updated, isFalse);
      expect(result.sortedFile, '${lines.join('\n')}\n');
    });
  });

  group('remove duplicates (--remove-duplicates)', () {
    test('is off by default', () {
      final lines = [
        "import 'dart:math';",
        "import 'dart:math';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo');

      expect(result.duplicatesRemoved, 0);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:math';
import 'dart:math';

void main() {}
''',
      );
    });

    test('folds an identical directive into the first one', () {
      final lines = [
        "import 'package:demo/z.dart';",
        "import 'dart:math';",
        "import 'package:demo/z.dart';",
        "import 'dart:math';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(removeDuplicates: true));

      expect(result.duplicatesRemoved, 2);
      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:math';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('matches a wrapped directive against its one-line twin', () {
      final lines = [
        "import 'package:collection/collection.dart' show IterableExtension;",
        "import 'package:collection/collection.dart'",
        '    show IterableExtension;',
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(removeDuplicates: true));

      expect(result.duplicatesRemoved, 1);
    });

    test('keeps imports that differ by prefix', () {
      final lines = [
        "import 'package:demo/z.dart' as a;",
        "import 'package:demo/z.dart' as b;",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(removeDuplicates: true));

      expect(result.duplicatesRemoved, 0);
      expect(result.sortedFile, contains("as a;"));
      expect(result.sortedFile, contains("as b;"));
    });

    test('keeps imports that differ by show clause', () {
      final lines = [
        "import 'package:demo/z.dart' show Foo;",
        "import 'package:demo/z.dart' show Bar;",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(removeDuplicates: true));

      expect(result.duplicatesRemoved, 0);
    });

    test('keeps a duplicate whose trailing comment differs', () {
      final lines = [
        "import 'dart:math'; // for max",
        "import 'dart:math';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(removeDuplicates: true));

      expect(
        result.duplicatesRemoved,
        0,
        reason: 'dropping one would drop what its comment says',
      );
    });

    test('an import inside a block comment is not a duplicate of a real one',
        () {
      final lines = [
        "import 'dart:math';",
        '',
        '/*',
        "import 'dart:math';",
        '*/',
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(removeDuplicates: true));

      expect(result.duplicatesRemoved, 0);
      expect(result.sortedFile, contains("/*\nimport 'dart:math';\n*/"));
    });

    test('deduplicates exports too', () {
      final lines = [
        "export 'package:demo/a.dart';",
        "export 'package:demo/a.dart';",
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(
              noComments: true, sortExports: true, removeDuplicates: true));

      expect(result.duplicatesRemoved, 1);
      expect(result.sortedFile, "export 'package:demo/a.dart';\n");
    });
  });

  group('flat ordering (--flat)', () {
    final mixed = [
      "import 'package:flutter/material.dart';",
      "import 'package:args/args.dart';",
      "import 'dart:io';",
      "import 'helper.dart';",
      "import 'package:demo/app.dart';",
      '',
      'void main() {}',
    ];

    test('is off by default', () {
      final result = sortImports(mixed, 'demo');

      expect(result.sortedFile, contains('// Flutter imports:'));
    });

    test('emits dart, then package, then relative — alphabetical', () {
      final result =
          sortImports(mixed, 'demo', options: SortOptions(flat: true));

      expect(
        result.sortedFile,
        '''
import 'dart:io';

import 'package:args/args.dart';
import 'package:demo/app.dart';
import 'package:flutter/material.dart';

import 'helper.dart';

void main() {}
''',
      );
    });

    test('writes a blank line where the section changes, like dart format', () {
      final result =
          sortImports(mixed, 'demo', options: SortOptions(flat: true));
      final blanks = result.sortedFile
          .trimRight()
          .split('\n')
          .asMap()
          .entries
          .where((e) => e.value.isEmpty)
          .map((e) => e.key)
          .toList();

      expect(
        blanks.first,
        1,
        reason: 'dart format 3.13+ writes that line itself. With none here it '
            'added all three and the next run took them away again, so the '
            'two tools undid each other every run — issue #1, in the one mode '
            'that had no separator at all',
      );
      expect(
        blanks,
        hasLength(3),
        reason: 'dart:/package:, package:/relative, and the body below',
      );
    });

    test('--no-blank-lines gives the tight run back', () {
      final result = sortImports(mixed, 'demo',
          options: SortOptions(flat: true, noBlankLines: true));

      expect(
        result.sortedFile,
        '''
import 'dart:io';
import 'package:args/args.dart';
import 'package:demo/app.dart';
import 'package:flutter/material.dart';
import 'helper.dart';

void main() {}
''',
        reason: 'the lint reads order, not spacing, so asking for no blank '
            'lines is still an answer it accepts',
      );
    });

    test('does not single out flutter, which is what breaks the lint', () {
      final result =
          sortImports(mixed, 'demo', options: SortOptions(flat: true));
      final body = result.sortedFile;

      expect(
        body.indexOf("package:args"),
        lessThan(body.indexOf("package:flutter")),
        reason: 'alphabetical among package: imports, flutter included',
      );
    });

    test('writes no group comments at all', () {
      final result = sortImports(mixed, 'demo',
          options: SortOptions(emojis: true, flat: true));

      expect(result.sortedFile, isNot(contains('//')));
    });

    test('puts exports in their own block below the imports', () {
      final lines = [
        "export 'package:demo/z.dart';",
        "import 'dart:io';",
        "export 'package:demo/a.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(flat: true, sortExports: true));

      expect(
        result.sortedFile,
        '''
import 'dart:io';

export 'package:demo/a.dart';
export 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('re-running a flat file makes no change', () {
      const sorted = '''
import 'dart:io';

import 'package:args/args.dart';

import 'helper.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(flat: true));

      expect(result.updated, isFalse);
    });

    test('grouping options are ignored rather than half-applied', () {
      final result = sortImports(mixed, 'demo',
          options: SortOptions(
              flat: true, groupProjectByFolder: true, testImports: true));

      expect(result.sortedFile, isNot(contains('//')));
      expect(
        result.sortedFile,
        sortImports(mixed, 'demo', options: SortOptions(flat: true)).sortedFile,
        reason: 'grouping options shape groups, and flat has none — switching '
            'them on has to change nothing at all, rather than half of it',
      );
    });
  });

  group('relative imports (--relative-imports)', () {
    test('is off by default', () {
      final lines = [
        "import 'package:demo/src/foo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo', libRelativePath: 'a.dart');

      expect(
          result.sortedFile, contains("import 'package:demo/src/foo.dart';"));
    });

    test('rewrites a package: uri as a path from this file', () {
      final lines = [
        "import 'package:demo/src/foo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'a.dart');

      expect(result.sortedFile, startsWith("import 'src/foo.dart';"));
    });

    test('walks up out of a sibling folder', () {
      final lines = [
        "import 'package:demo/src/foo.dart';",
        "import 'package:demo/src/p2/foo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'src/p2/bar.dart');

      expect(result.sortedFile, contains("import '../foo.dart';"));
      expect(result.sortedFile, contains("import 'foo.dart';"));
    });

    test('leaves another package alone', () {
      final lines = [
        "import 'package:http/http.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'a.dart');

      expect(result.sortedFile, contains("import 'package:http/http.dart';"));
    });

    test('does nothing without a path to be relative to', () {
      final lines = [
        "import 'package:demo/src/foo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true));

      expect(
          result.sortedFile, contains("import 'package:demo/src/foo.dart';"));
    });

    test('keeps the prefix and the trailing comment', () {
      final lines = [
        "import 'package:demo/src/foo.dart' as foo; // why",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'a.dart');

      expect(
        result.sortedFile,
        startsWith("import 'src/foo.dart' as foo; // why"),
      );
    });

    test('a rewritten uri can then be seen as a duplicate', () {
      final lines = [
        "import 'package:demo/src/foo.dart';",
        "import 'src/foo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(
              noComments: true, relativeImports: true, removeDuplicates: true),
          libRelativePath: 'a.dart');

      expect(result.duplicatesRemoved, 1);
    });

    test('rewrites a uri written on the line after the keyword', () {
      // The text used to keep the package: uri while the sort key became the
      // relative one, so the import was filed among the relative imports.
      final lines = [
        "import 'package:http/http.dart';",
        'import',
        "    'package:demo/src/foo.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'a.dart');

      expect(
        result.sortedFile,
        "import 'package:http/http.dart';\n"
        '\n'
        'import\n'
        "    'src/foo.dart';\n"
        '\n'
        'void main() {}\n',
      );
    });

    test('rewrites every target of a conditional import', () {
      final lines = [
        "import 'package:demo/src/stub.dart'",
        "    if (dart.library.io) 'package:demo/src/io.dart'",
        "    if (dart.library.js_interop) 'package:demo/src/web.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'a.dart');

      expect(
        result.sortedFile,
        startsWith(
          "import 'src/stub.dart'\n"
          "    if (dart.library.io) 'src/io.dart'\n"
          "    if (dart.library.js_interop) 'src/web.dart';\n",
        ),
      );
    });

    test('refuses to run beside --package-imports', () {
      expect(
        () => sortImports(["import 'a.dart';"], 'demo',
            options: SortOptions(
                noComments: true, relativeImports: true, packageImports: true),
            libRelativePath: 'b.dart'),
        throwsArgumentError,
      );
    });

    test('never rewrites a uri quoted in the trailing comment', () {
      final lines = [
        "import 'package:demo/src/foo.dart'; // was 'package:demo/old.dart'",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(noComments: true, relativeImports: true),
          libRelativePath: 'a.dart');

      expect(
        result.sortedFile,
        startsWith("import 'src/foo.dart'; // was 'package:demo/old.dart'"),
      );
    });
  });

  group('package imports (--package-imports)', () {
    String sortPackaged(List<String> lines, String from) =>
        sortImports([...lines, '', 'void main() {}'], 'demo',
                options: SortOptions(noComments: true, packageImports: true),
                libRelativePath: from)
            .sortedFile;

    test('is off by default', () {
      final result = sortImports(
          ["import 'src/foo.dart';", '', 'void main() {}'], 'demo',
          options: SortOptions(noComments: true), libRelativePath: 'a.dart');

      expect(result.sortedFile, startsWith("import 'src/foo.dart';"));
    });

    test('rewrites a relative uri as a package: uri of this package', () {
      expect(
        sortPackaged(["import '../foo.dart';"], 'src/p2/bar.dart'),
        startsWith("import 'package:demo/src/foo.dart';"),
      );
    });

    test('rewrites a uri written as adjacent strings as one (#336)', () {
      expect(
        sortPackaged([
          "import 'package:z/z.dart';",
          "import 'src/' 'b.dart';",
          "import 'c/'",
          "    'd.dart' show D;",
          "import 'e/' /* legacy */ 'f.dart';",
          "import r'g/' r'h.dart';",
          "import 'i/' \"it's.dart\";",
          "import 'dart:io';",
        ], 'x.dart'),
        "import 'dart:io';\n\n"
        "import 'package:z/z.dart';\n\n"
        "import 'package:demo/c/d.dart' show D;\n"
        "import 'package:demo/e/f.dart' /* legacy */ ;\n"
        "import r'package:demo/g/h.dart';\n"
        'import "package:demo/i/it\'s.dart";\n'
        "import 'package:demo/src/b.dart';\n\n"
        'void main() {}\n',
      );
      expect(
        sortImports(["import 'package:demo/' 'b.dart';", '', 'void main() {}'],
                'demo',
                options: SortOptions(noComments: true, relativeImports: true),
                libRelativePath: 'x.dart')
            .sortedFile,
        "import 'b.dart';\n\nvoid main() {}\n",
      );
    });

    test('resolves a sibling and a ./ path', () {
      expect(
        sortPackaged(
          ["import './widgets/card.dart';", "import 'theme.dart';"],
          'features/home/view.dart',
        ),
        startsWith(
          "import 'package:demo/features/home/theme.dart';\n"
          "import 'package:demo/features/home/widgets/card.dart';\n",
        ),
      );
    });

    test('stops a .. at lib/, as Dart resolves it (#371)', () {
      // Against package:demo/src/a.dart, `..` never leaves the package.
      expect(
        sortPackaged(["import '../../b.dart';"], 'src/a.dart'),
        startsWith("import 'package:demo/b.dart';"),
      );
      expect(
        sortPackaged(["import '../test/fake.dart';"], 'a.dart'),
        startsWith("import 'package:demo/test/fake.dart';"),
      );
    });

    test('leaves dart:, package: and root-relative uris alone', () {
      final sorted = sortPackaged(
        [
          "import 'dart:io';",
          "import 'package:http/http.dart';",
          "import '/features/x.dart';",
        ],
        'a.dart',
      );

      expect(sorted, contains("import 'dart:io';"));
      expect(sorted, contains("import 'package:http/http.dart';"));
      expect(sorted, contains("import '/features/x.dart';"));
    });

    test('does nothing outside lib/', () {
      final result = sortImports(
          ["import 'helpers.dart';", '', 'void main() {}'], 'demo',
          options: SortOptions(noComments: true, packageImports: true));

      expect(result.sortedFile, startsWith("import 'helpers.dart';"));
    });

    test('keeps the prefix, the show clause and the trailing comment', () {
      expect(
        sortPackaged(
          ["import 'src/foo.dart' as foo show Foo; // why"],
          'a.dart',
        ),
        startsWith(
            "import 'package:demo/src/foo.dart' as foo show Foo; // why"),
      );
    });

    test('rewrites every target of a conditional import', () {
      expect(
        sortPackaged(
          [
            "import 'stub.dart'",
            "    if (dart.library.io) 'io.dart'",
            "    if (dart.library.js_interop == 'true') 'web.dart';",
          ],
          'src/a.dart',
        ),
        startsWith(
          "import 'package:demo/src/stub.dart'\n"
          "    if (dart.library.io) 'package:demo/src/io.dart'\n"
          "    if (dart.library.js_interop == 'true') "
          "'package:demo/src/web.dart';\n",
        ),
        reason: "the `== 'true'` value is quoted too, but it is not a path",
      );
    });

    test('rewrites a uri written on the line after the keyword', () {
      expect(
        sortPackaged(['import', "    '../foo.dart';"], 'src/a.dart'),
        startsWith("import\n    'package:demo/foo.dart';\n"),
      );
    });

    test('a rewritten uri can then be seen as a duplicate', () {
      final result = sortImports([
        "import 'package:demo/src/foo.dart';",
        "import 'src/foo.dart';",
        '',
        'void main() {}',
      ], 'demo',
          options: SortOptions(
              noComments: true, packageImports: true, removeDuplicates: true),
          libRelativePath: 'a.dart');

      expect(result.duplicatesRemoved, 1);
    });

    test('is stable: a second run changes nothing', () {
      final once = sortPackaged(
        ["import '../foo.dart';", "import 'package:http/http.dart';"],
        'src/a.dart',
      );
      final twice = sortImports(const LineSplitter().convert(once), 'demo',
          options: SortOptions(noComments: true, packageImports: true),
          libRelativePath: 'src/a.dart');

      expect(twice.updated, isFalse);
    });
  });

  group('exports kept as written (--no-rewrite-exports, #424)', () {
    const conditional = "export 'stub.dart'\n"
        "    if (dart.library.io) 'io.dart'\n"
        "    if (dart.library.html) 'package:demo/src/web.dart';";
    final lines = [
      "import '../foo.dart';",
      "import 'package:demo/src/bar.dart';",
      ...conditional.split('\n'),
      "export 'b.dart';",
      "export '../a.dart';",
      "export 'package:demo/src/c.dart';",
    ];

    String sorted(SortOptions options) {
      ImportSortData sort(List<String> lines) => sortImports(lines, 'demo',
          options: options, libRelativePath: 'src/barrel.dart');
      final result = sort(lines);
      final again = sort(const LineSplitter().convert(result.sortedFile));
      expect(again.updated, isFalse, reason: 'a second run changes nothing');
      return result.sortedFile;
    }

    test('package_imports rewrites the imports and only sorts the exports', () {
      const options = SortOptions(
          sortExports: true, packageImports: true, rewriteExports: false);

      expect(sorted(options), '''
// Project imports:
import 'package:demo/foo.dart';
import 'package:demo/src/bar.dart';

// Project exports:
export 'package:demo/src/c.dart';

export '../a.dart';
export 'b.dart';
$conditional
''');
    });

    test('relative_imports does the same', () {
      const options = SortOptions(
          sortExports: true, relativeImports: true, rewriteExports: false);

      expect(sorted(options), '''
// Project imports:
import '../foo.dart';
import 'bar.dart';

// Project exports:
export 'package:demo/src/c.dart';

export '../a.dart';
export 'b.dart';
$conditional
''');
    });

    test('left out, the exports are rewritten too', () {
      expect(
        sorted(const SortOptions(sortExports: true, packageImports: true)),
        allOf(
          contains("export 'package:demo/a.dart';\n"),
          contains("export 'package:demo/src/stub.dart'\n"
              "    if (dart.library.io) 'package:demo/src/io.dart'\n"
              "    if (dart.library.html) 'package:demo/src/web.dart';"),
        ),
      );
    });
  });

  group('group_project_by_folder_depth', () {
    test('a sub-folder named like a file does not split its folder (#165)', () {
      final result = sortImports([
        "import 'package:demo/a/models.dart';",
        "import 'package:demo/a/widgets.dart';",
        "import 'package:demo/a/models/user.dart';",
        "import '../up.dart';",
        "import 'here.dart';",
      ], 'demo', options: SortOptions(groupProjectByFolder: true));

      expect(
        result.sortedFile,
        '// Project imports:\n'
        "import 'package:demo/a/models.dart';\n"
        "import 'package:demo/a/widgets.dart';\n"
        '\n'
        "import 'package:demo/a/models/user.dart';\n"
        '\n'
        "import '../up.dart';\n"
        '\n'
        "import 'here.dart';\n",
      );
    });

    test('depth 0 keeps one group per full folder path', () {
      final lines = [
        "import 'package:demo/features/pedidos/presentation/a.dart';",
        "import 'package:demo/features/clientes/domain/b.dart';",
        "import 'package:demo/core/util/c.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(groupProjectByFolder: true));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/core/util/c.dart';

import 'package:demo/features/clientes/domain/b.dart';

import 'package:demo/features/pedidos/presentation/a.dart';

void main() {}
''',
      );
    });

    test('depth 1 groups by the first segment after the package root', () {
      final lines = [
        "import 'package:demo/features/pedidos/presentation/a.dart';",
        "import 'package:demo/features/clientes/domain/b.dart';",
        "import 'package:demo/core/util/c.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(
              groupProjectByFolder: true, groupProjectByFolderDepth: 1));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/core/util/c.dart';

import 'package:demo/features/clientes/domain/b.dart';
import 'package:demo/features/pedidos/presentation/a.dart';

void main() {}
''',
      );
    });

    test('depth 2 splits the two feature folders apart', () {
      final lines = [
        "import 'package:demo/features/pedidos/presentation/a.dart';",
        "import 'package:demo/features/clientes/domain/b.dart';",
        "import 'package:demo/core/util/c.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(
              groupProjectByFolder: true, groupProjectByFolderDepth: 2));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/core/util/c.dart';

import 'package:demo/features/clientes/domain/b.dart';

import 'package:demo/features/pedidos/presentation/a.dart';

void main() {}
''',
      );
    });

    test('a depth above zero turns folder grouping on by itself', () {
      final lines = [
        "import 'package:demo/features/pedidos/presentation/a.dart';",
        "import 'package:demo/features/clientes/domain/b.dart';",
        "import 'package:demo/core/util/c.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(groupProjectByFolderDepth: 1));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/core/util/c.dart';

import 'package:demo/features/clientes/domain/b.dart';
import 'package:demo/features/pedidos/presentation/a.dart';

void main() {}
''',
      );
    });

    test('a relative import with no folder has an empty key', () {
      final lines = [
        "import 'package:demo/features/pedidos/a.dart';",
        "import 'vizinho.dart';",
        '',
        'void main() {}',
      ];

      final result = sortImports(lines, 'demo',
          options: SortOptions(groupProjectByFolderDepth: 1));

      expect(
        result.sortedFile,
        '''
// Project imports:
import 'package:demo/features/pedidos/a.dart';

import 'vizinho.dart';

void main() {}
''',
      );
    });

    test('re-running a depth-grouped file makes no change', () {
      const sorted = '''
// Project imports:
import 'package:demo/core/util/c.dart';

import 'package:demo/features/clientes/domain/b.dart';
import 'package:demo/features/pedidos/presentation/a.dart';

void main() {}
''';

      final result = sortImports(sorted.split('\n'), 'demo',
          options: SortOptions(
              groupProjectByFolder: true, groupProjectByFolderDepth: 1));

      expect(result.updated, isFalse);
    });
  });

  group('settles in one run', () {
    test('without sort_exports, an export header stays above a note (#163)',
        () {
      for (final (note, attach) in [
        ("@Deprecated('use c')", false),
        ('// why b', true),
      ]) {
        final exported = sortImports([
          "import 'dart:async';",
          '',
          note,
          "export 'package:b/b.dart';",
          "export 'src/a.dart';",
        ], 'demo',
                options: SortOptions(sortExports: true, attachComments: attach))
            .sortedFile;
        expect(exported, contains('// Package exports:\n$note\n'));

        final plain = sortImports(exported.split('\n')..removeLast(), 'demo',
            options: SortOptions(attachComments: attach));
        expect(plain.updated, isFalse,
            reason: 'a run without sort_exports leaves the export block as '
                'written: $note');
      }
    });

    ImportSortData twice(
      List<String> lines, {
      bool attachComments = false,
      bool sortExports = false,
      bool noComments = false,
      bool flat = false,
      bool removeDuplicates = false,
      bool noBlankLines = false,
      bool groupProjectByFolder = false,
      bool separateRelativeImports = false,
      bool relativeImports = false,
      bool packageImports = false,
      bool rewriteExports = true,
      String? libRelativePath,
    }) {
      ImportSortData sort(List<String> lines) => sortImports(lines, 'demo',
          options: SortOptions(
              noComments: noComments,
              attachComments: attachComments,
              sortExports: sortExports,
              flat: flat,
              removeDuplicates: removeDuplicates,
              noBlankLines: noBlankLines,
              groupProjectByFolder: groupProjectByFolder,
              separateRelativeImports: separateRelativeImports,
              relativeImports: relativeImports,
              packageImports: packageImports,
              rewriteExports: rewriteExports),
          libRelativePath: libRelativePath);
      final first = sort(lines);
      // Split the way the CLI does: no empty element after the final newline.
      final second = sort(const LineSplitter().convert(first.sortedFile));
      // The text first: on a failure its diff shows what the second run moved.
      expect(second.sortedFile, first.sortedFile);
      expect(second.updated, isFalse,
          reason: 'a second run has to find nothing to do');
      return first;
    }

    test('a note on the import that sorts first stays attached', () {
      final result = twice(
        [
          "import 'package:http/http.dart';",
          '// why io',
          "import 'dart:io';",
          '',
          'void main() {}',
        ],
        attachComments: true,
      );

      expect(
        result.sortedFile,
        startsWith("// Dart imports:\n// why io\nimport 'dart:io';\n"),
        reason: 'the next run took the note under our header for the '
            "file's own header and moved it to the top",
      );
    });

    group('a /* */ note under --attach-comments (#123)', () {
      for (final attach in [true, false]) {
        test(
            'one on a single line right above moves (${attach ? 'on' : 'off'})',
            () {
          final result = twice(
            [
              "import 'package:demo/z.dart';",
              '/* why io */',
              "import 'dart:io';",
              '',
              'void main() {}',
            ],
            attachComments: attach,
          );

          expect(
            result.sortedFile,
            '''
// Dart imports:
/* why io */
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
            reason: 'only a // note was attached, and the /* */ one was left '
                'to explain main(); the option off, it is where dart format '
                'puts a /* */ written in front of the import (#347)',
          );
        });
      }

      test('one over several lines moves whole, blank lines in it too', () {
        final result = twice(
          [
            "import 'package:demo/z.dart';",
            '/*',
            ' * why io',
            '',
            ' * and why here',
            ' */',
            "import 'dart:io';",
            '',
            'void main() {}',
          ],
          attachComments: true,
        );

        expect(
          result.sortedFile,
          '''
// Dart imports:
/*
 * why io

 * and why here
 */
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
        );
      });

      test('one holding a commented-out header and import stays a comment', () {
        final result = twice(
          [
            "import 'package:demo/z.dart';",
            '/*',
            '// Dart imports:',
            "import 'dart:async';",
            '*/',
            "import 'dart:io';",
            '',
            'void main() {}',
          ],
          attachComments: true,
        );

        expect(
          result.sortedFile,
          '''
// Dart imports:
/*
// Dart imports:
import 'dart:async';
*/
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
          reason: 'what the comment holds is text: neither a directive nor a '
              'header of ours',
        );
      });

      test('one above an annotated import moves with both', () {
        final result = twice(
          [
            "import 'package:demo/z.dart';",
            '/* why io */',
            "@Deprecated('old')",
            "import 'dart:io';",
            '',
            'void main() {}',
          ],
          attachComments: true,
        );

        expect(
          result.sortedFile,
          '''
// Dart imports:
/* why io */
@Deprecated('old')
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
          reason: 'the annotation moved (#121) and the note stayed behind',
        );
      });

      test('one above a group header does not take the header along (#115)',
          () {
        final result = twice(
          [
            "import 'dart:io';",
            '',
            '/* TODO: drop b.dart */',
            '// Project imports:',
            "import 'b.dart';",
            "import 'a.dart';",
            '',
            'void main() {}',
          ],
          attachComments: true,
        );

        expect(
          result.sortedFile,
          '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'a.dart';
import 'b.dart';

/* TODO: drop b.dart */

void main() {}
''',
        );
      });

      test('one trailing the line above stays on that line', () {
        final result = twice(
          [
            "import 'package:demo/z.dart'; /* why z */",
            "import 'dart:io';",
            "import 'package:demo/y.dart'; /* why y,",
            '  over two lines */',
            "import 'dart:async';",
            '',
            'void main() {}',
          ],
          attachComments: true,
        );

        expect(
          result.sortedFile,
          '''
// Dart imports:
import 'dart:async';
import 'dart:io';

// Project imports:
import 'package:demo/y.dart'; /* why y,
  over two lines */
import 'package:demo/z.dart'; /* why z */

void main() {}
''',
        );
      });

      for (final doc in [
        ['/// Runs the app.'],
        ['/**', ' * Runs the app.', ' */'],
      ]) {
        test('a doc comment below the block stays there: ${doc.first}', () {
          final result = twice(
            [
              "import 'package:demo/z.dart';",
              "import 'dart:io';",
              '/* a note on main */',
              ...doc,
              'void main() {}',
            ],
            attachComments: true,
          );

          expect(
            result.sortedFile,
            '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

/* a note on main */
${doc.join('\n')}
void main() {}
''',
          );
        });
      }

      for (final flat in [false, true]) {
        test(
            'on the import that sorts first goes on top of a headerless block '
            '(${flat ? '--flat' : '--no-comments'})', () {
          final result = twice(
            [
              "import 'package:demo/z.dart';",
              '/* why io */',
              "import 'dart:io';",
            ],
            attachComments: true,
            noComments: !flat,
            flat: flat,
          );

          expect(
            result.sortedFile,
            startsWith("/* why io */\n\nimport 'dart:io';\n"),
          );
        });
      }

      test('turning the option back off leaves one header', () {
        final result = twice([
          '// Dart imports:',
          "import 'dart:io';",
          '',
          '// Project imports:',
          '/* why z */',
          "import 'package:demo/z.dart';",
          '',
          'void main() {}',
        ]);

        expect(
          result.sortedFile,
          '''
// Dart imports:
import 'dart:io';

// Project imports:
/* why z */
import 'package:demo/z.dart';

void main() {}
''',
        );
      });
    });

    test('an annotation moves with the import it annotates', () {
      final result = twice([
        "import 'b.dart';",
        "@Deprecated('use b')",
        "import 'a.dart';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Project imports:
@Deprecated('use b')
import 'a.dart';
import 'b.dart';

void main() {}
''',
        reason: 'left behind, it deprecated main()',
      );
    });

    test('an annotation wrapped over several lines moves whole (#49)', () {
      final result = twice([
        "import 'b.dart';",
        '@Deprecated(',
        "  'use b (the new one)',",
        ')',
        "import 'a.dart';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Project imports:
@Deprecated(
  'use b (the new one)',
)
import 'a.dart';
import 'b.dart';

void main() {}
''',
        reason: 'only its first line was read as the annotation, so the rest '
            'stayed behind and deprecated main()',
      );
    });

    test('a note between an annotation and its import moves with both (#117)',
        () {
      final result = twice([
        "import 'b.dart';",
        "@Deprecated('use b')",
        '// kept until 3.0',
        "import 'a.dart';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Project imports:
@Deprecated('use b')
// kept until 3.0
import 'a.dart';
import 'b.dart';

void main() {}
''',
        reason: 'without --attach-comments the note stopped the scan, and the '
            'annotation stayed behind and deprecated main()',
      );
    });

    test('a blank line between an annotation and its import moves too (#121)',
        () {
      final result = twice([
        "import 'package:demo/z.dart';",
        '',
        "@Deprecated('old')",
        '',
        "import 'dart:io';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Dart imports:
@Deprecated('old')

import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
        reason: 'the blank line stopped the scan, and the annotation stayed '
            'behind and deprecated main()',
      );
    });

    for (final flat in [false, true]) {
      test(
          'an annotation over a blank line on top of a headerless block '
          'keeps none (${flat ? '--flat' : '--no-comments'})', () {
        final result = twice(
          [
            "import 'package:demo/z.dart';",
            "@Deprecated('old')",
            '',
            "import 'dart:io';",
          ],
          noComments: !flat,
          flat: flat,
        );

        expect(
          result.sortedFile,
          startsWith("@Deprecated('old')\nimport 'dart:io';\n"),
          reason: 'dart format takes away a blank line under an annotation, '
              'and the next sort put it back (#333)',
        );
      });
    }

    test('a /* */ line between an annotation and its import moves too (#121)',
        () {
      final result = twice([
        "import 'package:demo/z.dart';",
        '/* io */',
        "@Deprecated('old')",
        '/* why */',
        "import 'dart:io';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Dart imports:
@Deprecated('old')
/* why */
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

/* io */

void main() {}
''',
        reason: 'the block comment stopped the scan, and the annotation stayed '
            'behind and deprecated main(); the note above it is a plain note',
      );
    });

    test('a /* */ over several lines under an annotation moves whole (#121)',
        () {
      final result = twice([
        "import 'package:demo/z.dart';",
        "@Deprecated('old')",
        '/*',
        "import 'dart:async';",
        '*/',
        "import 'dart:io';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Dart imports:
@Deprecated('old')
/*
import 'dart:async';
*/
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
        reason: 'the import inside the comment is text, not a directive',
      );
    });

    test('a /* */ opened inside a wrapped annotation moves with it', () {
      final result = twice([
        "import 'package:demo/z.dart';",
        '@Deprecated( /* why',
        " */ 'x')",
        "import 'dart:io';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Dart imports:
@Deprecated( /* why
 */ 'x')
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

void main() {}
''',
        reason: 'the scan read the comment as open to the end of the file and '
            'left the annotation behind, annotating nothing',
      );
    });

    for (final attachComments in [false, true]) {
      test(
          'an @ line inside a /* */ above a duplicate ends the run'
          '${attachComments ? ' (--attach-comments)' : ''}', () {
        final result = twice([
          "import 'package:demo/z.dart';",
          if (!attachComments) "@Deprecated('x')",
          '/* usage:',
          '@Foo(',
          '*/',
          "import 'package:demo/a.dart';",
          "import 'package:demo/a.dart';",
          '',
          'void main() {}',
        ], attachComments: attachComments, removeDuplicates: true);

        expect(
          result.sortedFile,
          '''
// Project imports:
${attachComments ? '' : "@Deprecated('x')\n"}/* usage:
@Foo(
*/
import 'package:demo/a.dart';
import 'package:demo/z.dart';

void main() {}
''',
          reason: 'the @ line was measured as an annotation that never closes, '
              'a span of 0, and --remove-duplicates looped forever',
        );
      });
    }

    test('an annotation on a declaration below the block stays there', () {
      final result = twice([
        "import 'package:demo/z.dart';",
        "import 'dart:io';",
        '',
        "@Deprecated('old')",
        '',
        '/* why */',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/z.dart';

@Deprecated('old')

/* why */
void main() {}
''',
        reason: 'no directive follows it, so it is not part of the block',
      );
    });

    test('a directive that never ends leaves the file as it is (#160)', () {
      for (final (lines, at) in [
        (
          [
            "import 'package:b/b.dart';",
            "import 'dart:io'",
            '',
            'void main() {',
            "  print('hi');",
            '  exit(0);',
            '}',
          ],
          2
        ),
        (["import 'package:b/b", "import 'dart:io';", 'void main() {}'], 1),
        (["import 'dart:io';", "import 'package:b/b.dart'", 'late int x;'], 2),
      ]) {
        final result = sortImports(lines, 'demo');

        expect(result.sortedFile, '${lines.join('\n')}\n', reason: '$lines');
        expect(result.updated, isFalse);
        expect(result.unterminatedAt, at, reason: '$lines');
      }
    });

    test('a directive with a condition, a show list or deferred still ends',
        () {
      final result = sortImports([
        "import 'package:b/b.dart'",
        "    if (dart.library.js_interop == 'true') 'package:b/web.dart'",
        '    show A,',
        '        B;',
        "import 'package:a/a.dart' deferred as a;",
      ], 'demo');

      expect(result.unterminatedAt, isNull);
      expect(
          result.sortedFile,
          startsWith('// Package imports:\n'
              "import 'package:a/a.dart' deferred as a;\n"));
    });

    test('a show list longer than 512 lines ends (#346)', () {
      final directive = [
        "import 'package:big/big.dart'",
        '    show',
        for (var i = 0; i < 600; i++) '        n$i,',
        '        last;',
      ];
      final lines = [...directive, "import 'dart:io';", '', 'void main() {}'];

      final result = sortImports(lines, 'demo');

      expect(result.unterminatedAt, isNull);
      expect(
        result.sortedFile,
        "// Dart imports:\nimport 'dart:io';\n\n"
        '// Package imports:\n${directive.join('\n')}\n\n'
        'void main() {}\n',
      );
      expect(directiveUris(lines), ['package:big/big.dart', 'dart:io']);

      // Still cut off at the first line no directive holds: a quote left open.
      lines[0] = "import 'package:big/big.dart";
      expect(sortImports(lines, 'demo').unterminatedAt, 1);
    });

    test('a raw-string URI ends its directive like any other (#202)', () {
      final lines = [
        "import r'package:b/b.dart';",
        "export r'src/c.dart';",
        r"import 'package:a/a.dart' if (dart.library.io) r'package:a/io.dart';",
        "import r\"dart:io\";",
        '',
        "part r'p.g.dart';",
      ];
      final result = sortImports(lines, 'demo',
          options: const SortOptions(sortExports: true));

      expect(result.unterminatedAt, isNull);
      expect(result.sortedFile, '''
// Dart imports:
import r"dart:io";

// Package imports:
import 'package:a/a.dart' if (dart.library.io) r'package:a/io.dart';
import r'package:b/b.dart';

// Project exports:
export r'src/c.dart';

part r'p.g.dart';
''');
      expect(directiveUris(lines), [
        'package:b/b.dart',
        'src/c.dart',
        'package:a/a.dart',
        'package:a/io.dart',
        'dart:io',
        'p.g.dart',
      ]);

      // A backslash escapes nothing in a raw string, so this one closes, and
      // the annotation is whole on its line.
      expect(
        sortImports([
          "import 'package:z/z.dart';",
          r"@Foo(r'\')",
          "import 'package:b/b.dart';",
        ], 'demo')
            .sortedFile,
        "// Package imports:\n@Foo(r'\\')\nimport 'package:b/b.dart';\n"
        "import 'package:z/z.dart';\n",
      );
    });

    test('code after a directive on its line is not part of it (#256)', () {
      // Read with the code after it, the directive never ended: the sort
      // failed the file, and --report, --deps and --move lost it.
      final result = sortImports([
        "import 'package:z/z.dart'; import 'dart:io'; // why",
        "import 'c.dart' as c; class X {}",
      ], 'demo');

      expect(result.unterminatedAt, isNull);
      expect(result.sortedFile, '''
// Dart imports:
import 'dart:io'; // why

// Package imports:
import 'package:z/z.dart';

// Project imports:
import 'c.dart' as c;

class X {}
''');
      for (final (directive, group) in [
        ("import 'b.dart' if (dart.library.io) 'b_io.dart';", 'imports'),
        ("export 'c.dart';", 'exports'),
      ]) {
        expect(
          sortImports(['$directive void main() {}'], 'demo',
                  options: const SortOptions(sortExports: true))
              .sortedFile,
          '// Project $group:\n$directive\n\nvoid main() {}\n',
        );
      }

      expect(
        directiveUris([
          "import 'c.dart'; void main() => print('x.dart');",
          "import 'a.dart' as a; import 'b.dart'; class X {}",
          "export 'e.dart'; void f() {}",
        ]),
        ['c.dart', 'a.dart', 'b.dart', 'e.dart'],
        reason: 'a string in the code after the `;` is no URI',
      );
      expect(onlyExports(["export 'a.dart'; void main() {}"]), isFalse);
      expect(onlyExports(["export 'a.dart'; export 'b.dart';"]), isTrue);
    });

    test('the directives end at the first declaration (#303)', () {
      // What Dart allows above a directive does not end them.
      expect(
        directiveUris([
          '#!/usr/bin/env dart',
          '// Copyright',
          '/// The library.',
          "@TestOn('vm')",
          '@Deprecated(',
          "  'use b',",
          ')',
          'library',
          '    a;',
          '',
          '/* a block',
          '   comment */',
          "@Deprecated('x')",
          "import 'b.dart';",
          "export 'c.dart'",
          '    show C;',
          "part 'd.dart';",
          '',
          'void main() {}',
        ]),
        ['b.dart', 'c.dart', 'd.dart'],
      );
      // A directive in a string after the code is text, as it always was.
      expect(
        directiveUris([
          "import 'a.dart';",
          '',
          "const s = '''",
          "import 'x.dart';",
          "''';",
          'void f() {',
          "  print(\"export 'y.dart';\");",
          '}',
          "final t = \"part 'z.dart';\";",
        ]),
        ['a.dart'],
      );
      // Dart refuses a directive below a declaration, so none is read there.
      expect(
        directiveUris(["import 'a.dart';", 'class A {}', "import 'b.dart';"]),
        ['a.dart'],
      );
    });

    test('a /* */ open after the ; keeps no code in the directive (#256)', () {
      // Kept in the body, the code was sorted above `import 'c.dart';`.
      expect(
        sortImports([
          "import 'c.dart';",
          "import 'dart:io'; void g() {} /* open",
          '  still comment',
          '*/',
        ], 'demo')
            .sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'c.dart';

void g() {} /* open
  still comment
*/
''',
      );
      expect(
        sortImports([
          "import 'c.dart';",
          "import 'dart:io'; /* why",
          '*/ void g() {}',
        ], 'demo')
            .sortedFile,
        '''
// Dart imports:
import 'dart:io'; /* why
*/

// Project imports:
import 'c.dart';

void g() {}
''',
      );

      expect(
        directiveUris(["import 'a.dart'; var s = 'z.dart'; /* x", '*/']),
        ['a.dart'],
      );
      expect(
        directiveUris(["import 'a.dart'; /* x", "*/ var s = 'z.dart';"]),
        ['a.dart'],
      );
      expect(onlyExports(["export 'a.dart'; void f() {} /* x", '*/']), isFalse);
      expect(onlyExports(["export 'a.dart'; /* x", '*/ void f() {}']), isFalse);
      expect(onlyExports(["export 'a.dart'; /* x", '*/']), isTrue);
    });

    test('an // ignore: over a split line covers each part (#256)', () {
      expect(
        sortImports([
          '// ignore: unused_import',
          "import 'b.dart'; import 'a.dart';",
        ], 'demo')
            .sortedFile,
        '// Project imports:\n'
        '// ignore: unused_import\n'
        "import 'a.dart';\n"
        '// ignore: unused_import\n'
        "import 'b.dart';\n",
      );
    });

    test('a raw string ending in a backslash hides no comment (#214)', () {
      // The comment mask read `\` as an escape in a raw string too, so the
      // string stayed open: `// why (` was code with an open `(`, and `'//'`
      // a comment that swallowed the `)`.
      for (final annotation in [r"@Foo(r'\') // why (", r"@Foo(r'\', '//')"]) {
        expect(
          sortImports([
            "import 'package:z/z.dart';",
            annotation,
            "import 'package:b/b.dart';",
            '',
            'void main() {}',
          ], 'demo')
              .sortedFile,
          '// Package imports:\n$annotation\nimport \'package:b/b.dart\';\n'
          "import 'package:z/z.dart';\n\nvoid main() {}\n",
          reason: annotation,
        );
      }
    });

    test('an annotation that never closes does not swallow an import', () {
      // In a file that does not compile yet, a stray `)` below can close it.
      // (`@Foo(r'(\')` used to stand in for one, but it closes: a backslash
      // escapes nothing in a raw string, #202.)
      final result = sortImports([
        "import 'package:z/z.dart';",
        "@Foo('(',",
        "import 'package:b/b.dart';",
        'final x = f(1));',
        "import 'package:a/a.dart';",
      ], 'demo');

      expect(
        result.sortedFile,
        contains("import 'package:a/a.dart';\n"
            "import 'package:b/b.dart';\n"
            "import 'package:z/z.dart';\n"),
        reason: 'the annotation spanned the import below it, and the two '
            'moved together as one block',
      );
    });

    test('an annotated export does not leave its annotation dangling', () {
      final result = twice(
        [
          "export 'b.dart';",
          "@Deprecated('use b')",
          "export 'a.dart';",
        ],
        sortExports: true,
      );

      expect(
        result.sortedFile,
        "// Project exports:\n@Deprecated('use b')\nexport 'a.dart';\n"
        "export 'b.dart';\n",
        reason: 'an annotation with nothing below it does not compile',
      );
    });

    test('past a library directive, an annotation moves with its import (#343)',
        () {
      final result = twice([
        'library;',
        '',
        "@Deprecated('use b2')",
        "import 'package:b/b.dart';",
        "import 'package:a/a.dart';",
      ]);

      expect(
        result.sortedFile,
        "library;\n\n// Package imports:\nimport 'package:a/a.dart';\n"
        "@Deprecated('use b2')\nimport 'package:b/b.dart';\n",
        reason: 'only with no library directive is the annotation on the '
            "first import the library's own",
      );
    });

    test('an annotation above the first directive stays on top', () {
      final result = twice([
        "@TestOn('vm')",
        "import 'package:test/test.dart';",
        "import 'dart:io';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        startsWith("@TestOn('vm')\n// Dart imports:\nimport 'dart:io';\n"),
        reason: 'dart format takes away a blank line under an annotation, '
            'and the next sort put it back (#333)',
      );
    });

    // With no header above the block, the next run read what was attached to
    // the first import as the file's own header, moved it, and
    // --exit-if-changed failed right after a sort.
    for (final flat in [false, true]) {
      test(
          'what sorts to the top of a headerless block settles '
          '(${flat ? '--flat' : '--no-comments'})', () {
        final result = twice(
          [
            "import 'package:http/http.dart';",
            '// why io',
            "@Deprecated('x')",
            '// ignore: unused_import',
            "import 'dart:io';",
            '',
            'void main() {}',
          ],
          attachComments: true,
          noComments: !flat,
          flat: flat,
        );

        expect(
          result.sortedFile,
          startsWith("// why io\n@Deprecated('x')\n"
              "// ignore: unused_import\nimport 'dart:io';\n"),
          reason: 'the // ignore: still has to sit right above its import',
        );
      });
    }

    // An annotation made two copies of an import differ, until a headerless
    // block wrote it on top and the next run folded them (#66).
    final copies = {
      'annotated copy first': [
        "import 'package:b/b.dart';",
        "@Deprecated('x')",
        "import 'package:a/a.dart';",
        "import 'package:a/a.dart';",
      ],
      'plain copy first': [
        "import 'package:b/b.dart';",
        "import 'package:a/a.dart';",
        "@Deprecated('x')",
        "import 'package:a/a.dart';",
      ],
    };
    for (final mode in ['grouped', '--flat', '--no-comments']) {
      final flat = mode == '--flat';
      final noComments = mode == '--no-comments';
      final top = mode == 'grouped'
          ? "// Package imports:\n@Deprecated('x')\n"
          : "@Deprecated('x')\n";

      for (final order in copies.keys) {
        test(
            'a duplicate folds in one run and keeps its annotation '
            '($mode, $order)', () {
          final result = twice(
            copies[order]!,
            removeDuplicates: true,
            noComments: noComments,
            flat: flat,
          );

          expect(result.duplicatesRemoved, 1);
          expect(
            result.sortedFile,
            "${top}import 'package:a/a.dart';\nimport 'package:b/b.dart';\n",
            reason: 'run 1 kept both copies, and run 2 folded them',
          );
        });
      }

      test('copies with different // ignore: lines are both kept ($mode)', () {
        final result = twice(
          [
            "import 'package:b/b.dart';",
            '// ignore: deprecated_member_use',
            "import 'package:a/a.dart';",
            '// ignore: unused_import',
            "import 'package:a/a.dart';",
          ],
          removeDuplicates: true,
          noComments: noComments,
          flat: flat,
        );

        expect(
          result.duplicatesRemoved,
          0,
          reason: 'a pragma suppresses the line below it only, so neither '
              'can move onto the other copy',
        );
        expect(
          result.sortedFile,
          contains('// ignore: deprecated_member_use\n'
              "import 'package:a/a.dart';\n"
              '// ignore: unused_import\n'
              "import 'package:a/a.dart';\n"),
        );
      });

      test(
          'an annotation on a dropped copy goes above the kept '
          '// ignore: ($mode)', () {
        final result = twice(
          [
            "import 'package:b/b.dart';",
            '// ignore: unused_import',
            "import 'package:a/a.dart';",
            "@Deprecated('x')",
            '// ignore: unused_import',
            "import 'package:a/a.dart';",
          ],
          removeDuplicates: true,
          noComments: noComments,
          flat: flat,
        );

        expect(result.duplicatesRemoved, 1);
        expect(
          result.sortedFile,
          '$top// ignore: unused_import\n'
          "import 'package:a/a.dart';\nimport 'package:b/b.dart';\n",
          reason: 'below the annotation the pragma would suppress nothing',
        );
      });
    }

    // Every dropped copy's annotations went onto the kept one, so one carried
    // by two copies showed up twice (#83).
    test('a duplicate carries each annotation over once', () {
      final result = twice(
        [
          "import 'package:b/b.dart';",
          "import 'package:a/a.dart';",
          '@A()',
          "import 'package:a/a.dart';",
          '@B()',
          "import 'package:a/a.dart';",
          '@A()',
          "import 'package:a/a.dart';",
        ],
        removeDuplicates: true,
      );

      expect(result.duplicatesRemoved, 3);
      expect(
        result.sortedFile,
        "// Package imports:\n@A()\n@B()\n"
        "import 'package:a/a.dart';\nimport 'package:b/b.dart';\n",
      );
    });

    test('a wrapped annotation is merged whole, not line by line', () {
      final result = twice(
        [
          "import 'package:a/a.dart';",
          '@A(',
          '  1,',
          ')',
          "import 'package:a/a.dart';",
          '@B(',
          '  1,',
          ')',
          "import 'package:a/a.dart';",
        ],
        removeDuplicates: true,
      );

      expect(
        result.sortedFile,
        "// Package imports:\n@A(\n  1,\n)\n@B(\n  1,\n)\n"
        "import 'package:a/a.dart';\n",
        reason: 'dropping the lines @A already has would leave @B( unclosed',
      );
    });

    // Cut line by line, a dropped copy's note lost every line the kept copy's
    // note also had (#87).
    final notes = {
      'a shared line': (
        ['// Needed by the legacy parser.', '// TODO: drop with v3'],
        ['// Needed by the new renderer.', '// TODO: drop with v3'],
      ),
      'a bare // between paragraphs': (
        ['// Kept for the legacy parser.', '//', '// See the guide.'],
        ['// Needed by the new renderer.', '//', '// Drop with v3.'],
      ),
    };
    for (final MapEntry(key: name, value: (kept, dropped)) in notes.entries) {
      test('a duplicate carries its note over whole ($name)', () {
        final result = twice(
          [
            "import 'package:b/b.dart';",
            ...kept,
            "import 'package:a/a.dart';",
            ...dropped,
            "import 'package:a/a.dart';",
          ],
          attachComments: true,
          removeDuplicates: true,
        );

        expect(result.duplicatesRemoved, 1);
        expect(
          result.sortedFile,
          '// Package imports:\n${[...kept, ...dropped].join('\n')}\n'
          "import 'package:a/a.dart';\nimport 'package:b/b.dart';\n",
        );
      });
    }

    // Once carried, a note sat right below the kept copy's own and the two
    // read as one, so a third copy's same note went on again (#88).
    test('a duplicate carries each note over once', () {
      final result = twice(
        [
          "import 'package:b/b.dart';",
          '// x',
          "import 'package:a/a.dart';",
          '// y',
          "import 'package:a/a.dart';",
          '// y',
          "import 'package:a/a.dart';",
        ],
        attachComments: true,
        removeDuplicates: true,
      );

      expect(result.duplicatesRemoved, 2);
      expect(
        result.sortedFile,
        '// Package imports:\n// x\n// y\n'
        "import 'package:a/a.dart';\nimport 'package:b/b.dart';\n",
      );
    });

    test('a line of spaces below a barrel is not code', () {
      final result = twice(
        ["export 'b.dart';", "export 'a.dart';", '  '],
        sortExports: true,
      );

      expect(
        result.sortedFile,
        "// Project exports:\nexport 'a.dart';\nexport 'b.dart';\n",
        reason: 'it left the barrel ending on blank lines (issue #6)',
      );
    });

    // Deleting a group's only import leaves its header above the blank line
    // that closed the group (#116).
    test('the header of a group emptied at the top is dropped', () {
      final result = twice([
        '// Dart imports:',
        '',
        '// Package imports:',
        "import 'package:http/http.dart';",
      ]);

      expect(
        result.sortedFile,
        "// Package imports:\nimport 'package:http/http.dart';\n",
      );
    });

    test('the header of a group emptied in the middle stays out of the code',
        () {
      final result = twice([
        '// Dart imports:',
        "import 'dart:io';",
        '',
        '// Package imports:',
        '',
        '// Project imports:',
        "import 'a.dart';",
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'a.dart';

void main() {}
''',
        reason: 'it moved below the block, above main()',
      );
    });

    test('the header of the last group, emptied, is dropped', () {
      final result = twice([
        '// Dart imports:',
        "import 'dart:io';",
        '',
        '// Project imports:',
        '',
        'void main() {}',
      ]);

      expect(
        result.sortedFile,
        "// Dart imports:\nimport 'dart:io';\n\nvoid main() {}\n",
      );
    });

    test('a header with a blank line or a doc comment under it is not doubled',
        () {
      expect(
        twice(['// Dart imports:', '', "import 'dart:io';"]).sortedFile,
        "// Dart imports:\nimport 'dart:io';\n",
      );
      expect(
        twice(['// Dart imports:', '/// Why.', "import 'dart:io';"]).sortedFile,
        "/// Why.\n\n// Dart imports:\nimport 'dart:io';\n",
      );
    });

    test('a header above exports left unsorted is not ours to drop', () {
      const file = '''
// Dart imports:
import 'dart:io';

// Project exports:
export 'a.dart';
''';

      expect(twice(const LineSplitter().convert(file)).updated, isFalse);
    });

    // A dropped copy's annotation went between the kept one's `/* c */` and
    // its import, and the next run moved the comment below the block (#428).
    for (final ignore in [false, true]) {
      for (final (flat, attachComments) in [
        (false, false),
        (true, false),
        (false, true),
      ]) {
        test(
            'an annotation is merged above a one-line /* */ '
            '(ignore: $ignore, flat: $flat, attach: $attachComments)', () {
          final pragma = [if (ignore) '// ignore: unused_import'];
          final result = twice(
            [
              "import 'package:a/a.dart';",
              ...pragma,
              "/* c */ import 'package:http/http.dart';",
              "@Deprecated('x')",
              ...pragma,
              "import 'package:http/http.dart';",
              '',
              'void main() {}',
            ],
            flat: flat,
            attachComments: attachComments,
            removeDuplicates: true,
          );

          // With attach_comments the note is the directive's from further up
          // too, and keeps its place.
          expect(
            result.sortedFile,
            [
              if (!flat) '// Package imports:',
              "import 'package:a/a.dart';",
              if (attachComments) '/* c */',
              "@Deprecated('x')",
              if (!attachComments) '/* c */',
              ...pragma,
              "import 'package:http/http.dart';",
              '',
              'void main() {}',
              '',
            ].join('\n'),
          );
        });
      }
    }

    test('three copies merge what they carry in source order (#428)', () {
      final result = twice([
        "import 'package:a/a.dart';",
        "/* a */ import 'package:http/http.dart';",
        '@A()',
        "/* b */ import 'package:http/http.dart';",
        '@B()',
        "/* c */ import 'package:http/http.dart';",
      ], flat: true, removeDuplicates: true);

      expect(
        result.sortedFile,
        [
          "import 'package:a/a.dart';",
          '@A()',
          '@B()',
          '/* a */ /* b */ /* c */',
          "import 'package:http/http.dart';",
          '',
        ].join('\n'),
      );
    });

    // Two one-line `/* */` on lines of their own: the next run read only the
    // lower one as the import's, and moved the other below the block (#442).
    for (final ignore in [false, true]) {
      for (final flat in [false, true]) {
        for (final notes in [
          ['c', 'd'],
          ['c', 'd', 'e'],
          ['c', 'c'],
          [null, 'd', 'e'],
        ]) {
          test(
              'merged /* */ notes stay with the import '
              '(notes: $notes, ignore: $ignore, flat: $flat)', () {
            final pragma = [if (ignore) '// ignore: unused_import'];
            final result = twice([
              "import 'package:a/a.dart';",
              for (final note in notes) ...[
                ...pragma,
                "${note == null ? '' : '/* $note */ '}"
                    "import 'package:http/http.dart';",
              ],
              '',
              'void main() {}',
            ], flat: flat, removeDuplicates: true);

            expect(
              result.sortedFile,
              [
                if (!flat) '// Package imports:',
                "import 'package:a/a.dart';",
                {
                  for (final note in notes)
                    if (note != null) '/* $note */',
                }.join(' '),
                ...pragma,
                "import 'package:http/http.dart';",
                '',
                'void main() {}',
                '',
              ].join('\n'),
            );
          });
        }
      }
    }

    for (final (what, copies, merged) in [
      (
        'an annotation does not part a // note from the /* */ under it',
        [
          ["import 'package:http/http.dart';"],
          ['@A()', '// why', '/* c */', "import 'package:http/http.dart';"],
          ['@B()', "import 'package:http/http.dart';"],
        ],
        ['@A()', '// why', '/* c */', '@B()'],
      ),
      (
        'a /* */ around an ignore line stays whole',
        [
          ["/* c */ import 'package:http/http.dart';"],
          [
            '@A()',
            '/* d',
            '// ignore: unused_import',
            '*/',
            "import 'package:http/http.dart';",
          ],
        ],
        ['@A()', '/* d', '// ignore: unused_import', '*/', '/* c */'],
      ),
      (
        'a note the kept line has already is not repeated',
        [
          ["/* c */ /* d */ import 'package:http/http.dart';"],
          ["/* c */ import 'package:http/http.dart';"],
        ],
        ['/* c */ /* d */'],
      ),
      (
        'a line that has the kept note already takes its place',
        [
          ["/* c */ import 'package:http/http.dart';"],
          ["/* c */ /* d */ import 'package:http/http.dart';"],
        ],
        ['/* c */ /* d */'],
      ),
      (
        'a // after the /* */ joins with it',
        [
          ["/* c */ import 'package:http/http.dart';"],
          ['/* d */ // e', "import 'package:http/http.dart';"],
        ],
        ['/* c */ /* d */ // e'],
      ),
    ]) {
      test('merged /* */ notes: $what (#442)', () {
        final result = twice([
          "import 'package:a/a.dart';",
          for (final copy in copies) ...copy,
        ], flat: true, removeDuplicates: true);

        expect(
          result.sortedFile,
          [
            "import 'package:a/a.dart';",
            ...merged,
            "import 'package:http/http.dart';",
            '',
          ].join('\n'),
        );
      });
    }

    // #41, #49 and #66 were all found by an ad-hoc fuzzer outside the
    // repository; this keeps one in it, with a fixed seed (#73).
    test('a second sort changes nothing, over generated inputs', () {
      const seed = 73;
      final random = Random(seed);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];
      bool chance(int percent) => random.nextInt(100) < percent;

      List<String> directive() {
        final export = chance(25);
        final uri = pick(const [
          'dart:async',
          'dart:io',
          'package:flutter/material.dart',
          'package:http/http.dart',
          'package:collection/collection.dart',
          'package:demo/a.dart',
          'package:demo/src/b.dart',
          'package:demo/src/c/d.dart',
          'a.dart',
          'src/b.dart',
          '../e.dart',
        ]);
        // Indented, or behind a comment, it is a directive all the same (#148).
        final indent = chance(20)
            ? pick(const ['  ', '\t', '/* c */ ', '/* c */ ', '/* d */ '])
            : '';
        final open = "$indent${export ? 'export' : 'import'} '$uri'";
        // `as` is for imports only.
        return switch (random.nextInt(export ? 5 : 6)) {
          0 => ['$open;'],
          1 => ['$open show A, B;'],
          2 => ['$open hide A;'],
          3 => [open, '    show A, B;'],
          4 => [open, '    show', '        A,', '        B;'],
          _ => ['$open as p;'],
        };
      }

      List<String> file() {
        final written = <List<String>>[];
        List<String> newOrCopy() {
          // Now and then an exact copy of a directive written above.
          if (written.isNotEmpty && chance(25)) {
            final copy = pick(written);
            // Whatever `/* */` is in front, still a copy (#428, #442).
            if (!chance(50)) return copy;
            final note = pick(const ['', '/* d */ ', '/* e */ ']);
            final bare = copy.first.replaceFirst(RegExp(r'/\* [cd] \*/ '), '');
            return ['$note$bare', ...copy.skip(1)];
          }
          written.add(directive());
          return written.last;
        }

        return [
          if (chance(30)) ...['// The file header.', if (chance(50)) ''],
          for (var n = 1 + random.nextInt(8); n > 0; n--) ...[
            if (chance(20)) '// note ${random.nextInt(3)}',
            if (chance(15))
              ...pick(const [
                ['@A()'],
                ['  @A()'],
                ["@Deprecated('x')"],
                ['@A(', '  1,', ')'],
              ]),
            if (chance(15)) '// ignore: unused_import',
            ...newOrCopy(),
            if (chance(15)) '',
          ],
          if (chance(60)) ...[if (chance(70)) '', 'void main() {}'],
        ];
      }

      for (var i = 0; i < 300; i++) {
        final lines = file();
        for (var combo = 0; combo < 4; combo++) {
          final rewrite = random.nextInt(3);
          final options = (
            flat: chance(25),
            noComments: chance(25),
            noBlankLines: chance(25),
            attachComments: chance(50),
            removeDuplicates: chance(50),
            sortExports: chance(50),
            groupProjectByFolder: chance(25),
            separateRelativeImports: chance(25),
            relativeImports: rewrite == 1,
            packageImports: rewrite == 2,
            rewriteExports: combo.isEven,
            libRelativePath: rewrite == 0
                ? null
                : pick(const ['a.dart', 'src/b.dart', 'src/c/d.dart']),
          );
          try {
            twice(
              lines,
              flat: options.flat,
              noComments: options.noComments,
              noBlankLines: options.noBlankLines,
              attachComments: options.attachComments,
              removeDuplicates: options.removeDuplicates,
              sortExports: options.sortExports,
              groupProjectByFolder: options.groupProjectByFolder,
              separateRelativeImports: options.separateRelativeImports,
              relativeImports: options.relativeImports,
              packageImports: options.packageImports,
              rewriteExports: options.rewriteExports,
              libRelativePath: options.libRelativePath,
            );
          } catch (_) {
            printOnFailure('seed $seed, case $i, combination $combo\n'
                '$options\ninput:\n${lines.join('\n')}');
            rethrow;
          }
        }
      }
    });
  });

  group('indented directives (#148)', () {
    test('are sorted and written back at column 0', () {
      final result = sortImports([
        "  import 'package:b/b.dart';",
        "\timport 'dart:io';",
        "/* legacy */ import 'dart:async';",
        '',
        'void main() {}',
      ], 'demo');

      expect(result.sortedFile, '''
// Dart imports:
/* legacy */
import 'dart:async';
import 'dart:io';

// Package imports:
import 'package:b/b.dart';

void main() {}
''');
      final again =
          sortImports(const LineSplitter().convert(result.sortedFile), 'demo');
      expect(again.updated, isFalse);
    });

    test('a /* */ in front of one stays with it through dart format (#347)',
        () {
      // What dart format writes for `/* legacy */ import 'dart:io';`.
      const formatted = '''
// Dart imports:
/* legacy */
import 'dart:io';

// Package imports:
import 'package:http/http.dart';
''';
      expect(
        sortImports(const LineSplitter().convert(formatted), 'demo').updated,
        isFalse,
        reason: 'the comment was moved to the top, away from its import',
      );

      final result = sortImports([
        "import 'package:http/http.dart';",
        '// ignore: unused_import',
        "/* legacy */ import 'dart:io';",
        "import 'dart:async';",
      ], 'demo');
      expect(
        result.sortedFile,
        "// Dart imports:\nimport 'dart:async';\n/* legacy */\n"
        "// ignore: unused_import\nimport 'dart:io';\n\n"
        "// Package imports:\nimport 'package:http/http.dart';\n",
        reason: 'the // ignore: stays right on its import',
      );
      final again =
          sortImports(const LineSplitter().convert(result.sortedFile), 'demo');
      expect(again.updated, isFalse);
    });

    test('an indented annotation moves with its import', () {
      final result = sortImports([
        "import 'package:b/b.dart';",
        "  @Deprecated('x')",
        "  import 'package:a/a.dart';",
        '',
        'void main() {}',
      ], 'demo');

      expect(result.sortedFile, '''
// Package imports:
  @Deprecated('x')
import 'package:a/a.dart';
import 'package:b/b.dart';

void main() {}
''');
    });

    test('inside a string, a template or a block comment are text', () {
      const tq = "'''";
      final lines = [
        "import 'dart:io';",
        '',
        'const s = $tq',
        "  import 'package:x/x.dart';",
        '$tq;',
        'const t = $tq',
        "\${$tq",
        "  import 'package:y/y.dart';",
        '$tq}',
        '$tq;',
        '/*',
        "  import 'package:z/z.dart';",
        '*/',
        "  // import 'package:w/w.dart';",
      ];

      expect(
          sortImports(lines, 'demo', options: SortOptions(noComments: true))
              .updated,
          isFalse);
      expect(directiveUris(lines), ['dart:io']);
    });

    test('a local named part is code, not a directive missing its ;', () {
      final lines = [
        "import 'dart:io';",
        '',
        'void main() {',
        "  var part = '';",
        "  part = 'x';",
        '  part',
        "      += 'y';",
        '}',
      ];
      final result =
          sortImports(lines, 'demo', options: SortOptions(noComments: true));

      expect(result.unterminatedAt, isNull);
      expect(result.updated, isFalse);
      expect(directiveUris(lines), ['dart:io']);
    });
  });

  test('a directive on the line a /* */ closes on is sorted (#197)', () {
    final lines = [
      "import 'package:b/b.dart';",
      '/* legacy',
      "*/ import 'dart:io'; // why",
      '',
      'void main() {}',
    ];
    final result = sortImports(lines, 'demo');

    expect(result.sortedFile, '''
// Dart imports:
import 'dart:io'; // why

// Package imports:
import 'package:b/b.dart';

/* legacy
*/

void main() {}
''');
    expect(lines[2], "*/ import 'dart:io'; // why", reason: 'input untouched');
    final again =
        sortImports(const LineSplitter().convert(result.sortedFile), 'demo');
    expect(again.updated, isFalse);

    // A header of ours above the comment is ours, or it stayed on one run
    // and went on the next.
    final headed = sortImports([
      '// Dart imports:',
      '/* legacy',
      "*/ import 'dart:io';",
    ], 'demo');
    expect(headed.sortedFile,
        "/* legacy\n*/\n\n// Dart imports:\nimport 'dart:io';\n");

    // An annotation above the comment stays on its import. Split only when
    // the loop reached the line, the import moved and the annotation was
    // left to annotate main().
    final annotated = sortImports([
      "import 'package:b/b.dart';",
      "@Deprecated('x')",
      '/* legacy',
      "*/ import 'dart:io';",
      '',
      'void main() {}',
    ], 'demo');
    expect(annotated.sortedFile, '''
// Dart imports:
@Deprecated('x')
/* legacy
*/
import 'dart:io';

// Package imports:
import 'package:b/b.dart';

void main() {}
''');

    // The split line still counts as one for the line number.
    final open = sortImports(
        ['/* legacy', "*/ import 'dart:io'", 'void main() {}'], 'demo');
    expect(open.unterminatedAt, 2);
  });

  test('an annotation or // ignore: where a /* */ closes stays on (#212)', () {
    for (final note in [
      "@Deprecated('use b')",
      '// ignore: depend_on_referenced_packages',
    ]) {
      final result = sortImports([
        "import 'package:b/b.dart';",
        '/* legacy',
        '*/ $note',
        "import 'dart:io';",
        '',
        'void main() {}',
      ], 'demo');

      expect(
        result.sortedFile,
        "// Dart imports:\n$note\nimport 'dart:io';\n\n"
        "// Package imports:\nimport 'package:b/b.dart';\n\n"
        '/* legacy\n*/\n\nvoid main() {}\n',
        reason: note,
      );
      final again =
          sortImports(const LineSplitter().convert(result.sortedFile), 'demo');
      expect(again.updated, isFalse, reason: note);
    }

    // With no directive below it, the line is left as it is.
    final lines = ['/* legacy', '*/ @override', 'void main() {}'];
    expect(sortImports(["import 'dart:io';", ...lines], 'demo').sortedFile,
        "// Dart imports:\nimport 'dart:io';\n\n${lines.join('\n')}\n");
  });
}
