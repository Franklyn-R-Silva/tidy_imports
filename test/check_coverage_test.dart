// Dart imports:
import 'dart:io';

// Package imports:
import 'package:test/test.dart';

void main() {
  test('tool/check_coverage.dart counts two files that share a name (#351)',
      () {
    final temp = Directory.systemTemp.createTempSync('tidy_lcov_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final lcov = File('${temp.path}/lcov.info')
      ..writeAsStringSync('SF:/repo/lib/src/config.dart\nLF:100\nLH:100\n'
          'end_of_record\n'
          'SF:/repo/lib/src/mcp/config.dart\nLF:100\nLH:0\nend_of_record\n');

    final result = Process.runSync(
        Platform.resolvedExecutable, ['tool/check_coverage.dart', lcov.path]);

    expect(result.stderr, contains('Coverage fell to  50.0% of 200 lines'));
    expect(result.stdout, contains('/repo/lib/src/mcp/config.dart'));
  });
}
