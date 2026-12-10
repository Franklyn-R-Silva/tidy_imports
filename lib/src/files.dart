// Dart imports:
import 'dart:io';

/// The directories the sorter walks by default, in the root and in every
/// sub-package: below the root, a folder with a `pubspec.yaml` of its own is
/// walked as a run inside it walks it, its standard directories alone (#152).
const standardDirectories = [
  'lib',
  'src',
  'bin',
  'test',
  'tests',
  'test_driver',
  'integration_test',
  'packages',
];

/// Directories the import *report* reads on top of [standardDirectories].
///
/// They are never sorted, the root's or a sub-package's (#152) — nobody asked
/// for `example/` to be reformatted — but a directive in them is still a
/// reason for a `lib/` file to exist. `web/`
/// holds the only entry point a Dart web project has; `example/` and `tool/`
/// are pub conventions; `benchmark/` is common; `hook/` holds the build hooks
/// pub runs for every package that depends on this one. Leaving them out made
/// every file — and every dependency — used only from there look unused.
const reportDirectories = ['example', 'tool', 'web', 'benchmark', 'hook'];

/// Returns all dart files found in [standardDirectories], plus any
/// [extraDirectories], the workspace [members] (project-relative folders such
/// as `apps/mobile`) and files matching [includeFiles].
///
/// A sub-package — a folder with a `pubspec.yaml` below the root, a member
/// too — is walked as a run inside it walks it: its [standardDirectories]
/// alone, so its `tool/`, `example/` and the files beside its pubspec are left
/// out, and a run from the root and one in each package (the way melos runs
/// it) cover the same files (#152). The report, whose importers sit anywhere,
/// reads it whole with [wholePackages].
///
/// [includeFiles] extends discovery with regexes on project-relative POSIX
/// paths including the leading slash (such as `/apps/mobile/lib/main.dart`).
/// An empty list keeps the standard walk. Links, hidden directories and package
/// build output stay excluded even when an inclusion pattern matches them.
///
/// Positional [args] are treated as regular expressions matched against the
/// same project-relative path (#65): matched against the absolute path, a
/// pattern like `test` also took every file of a project cloned into a folder
/// with `test` in its name. Throws a [FormatException] with a readable message
/// if a pattern is not valid — callers are expected to report it and exit.
Map<String, File> dartFiles(
  String currentPath,
  List<String> args, {
  List<String> extraDirectories = const [],
  List<String> includeFiles = const [],
  List<String> members = const [],
  bool wholePackages = false,
}) {
  final enter = wholePackages ? null : standardDirectories;
  final includeMatchers = compilePatterns(includeFiles, 'include_files entry');
  final dartFiles = <String, File>{};

  // The project-relative path with a leading slash, which every pattern sees.
  String relative(String path) {
    final suffix = toPosix(path.substring(currentPath.length));
    return suffix.startsWith('/') ? suffix : '/$suffix';
  }

  final allContents = [
    for (final dir in [...standardDirectories, ...extraDirectories, ...members])
      ..._readDir(currentPath, dir, enter: enter),
  ];

  for (final fileOrDir in allContents) {
    if (fileOrDir is File && fileOrDir.path.endsWith('.dart')) {
      dartFiles[fileOrDir.path] = fileOrDir;
    }
  }

  // Inclusions add files outside the standard directories (issue #24).
  // Reuse the existing walk so hidden directories and build output stay out.
  if (includeMatchers.isNotEmpty) {
    for (final entity in _readDir(currentPath, '')) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (includeMatchers.any((m) => m.hasMatch(relative(entity.path)))) {
        dartFiles[entity.path] = entity;
      }
    }
  }

  // Filter down to the patterns passed as positional args, if any were.
  //
  // This used to activate only when some argument ended in the literal text
  // `dart`, so `tidy_imports "lib/src/*"` — an example from the tool's own
  // help — silently sorted the whole project instead of that folder. Any
  // positional argument is a filter now — including one that starts with `-`,
  // which only reaches here after `--`: dropping it sorted every file while
  // `--report` applied the same pattern, or threw on it.
  final patterns = args;
  if (patterns.isEmpty) return dartFiles;

  final matchers = filePatterns(currentPath, patterns);
  final filesToKeep = <String, File>{};
  for (final fileName in dartFiles.keys) {
    for (final matcher in matchers) {
      if (matcher.hasMatch(relative(fileName))) {
        filesToKeep[fileName] = dartFiles[fileName]!;
        break;
      }
    }
  }
  return filesToKeep;
}

/// Compiles the positional [args] the way [dartFiles] matches them.
///
/// An argument naming an existing file matches that file alone (#47). As a
/// regular expression, `lib/main.dart` also matched `packages/app/lib/main.dart`
/// and `lib/mainxdart.dart`, and the `lib\main.dart` a Windows editor hands
/// over matched nothing. Anything else is a regular expression, as documented.
/// An empty one throws a [FormatException]: a script's unset `"$FILE"` sorted
/// the whole project (#338).
List<RegExp> filePatterns(String currentPath, List<String> args) {
  if (args.contains('')) {
    throw const FormatException('a blank file pattern matches every file.');
  }
  return [
    for (final arg in args)
      if (projectRelative(currentPath, arg) case final relative?)
        RegExp('^${RegExp.escape('/$relative')}\$')
      else
        ...compilePatterns([arg], 'file pattern'),
  ];
}

/// [arg] as a normalised path relative to [currentPath], when it names an
/// existing file inside it; null otherwise, and [filePatterns] reads it as a
/// regular expression. With [mustExist] false the file need not exist: an
/// editor hands `--stdin` the path of a buffer that may not be saved yet.
String? projectRelative(
  String currentPath,
  String arg, {
  bool mustExist = true,
}) {
  final root = toPosix(currentPath);
  final file = File(File(arg).isAbsolute ? arg : '$root/$arg');
  if (mustExist && !file.existsSync()) return null;
  var path = toPosix(file.path);
  if (!path.startsWith('$root/')) {
    // An editor names the file through a link above the project while the
    // current directory is the resolved one, or the other way round (#104):
    // find the folder on the way that is the project, and keep what is below
    // it as written, so a link inside the project is still seen.
    final project = Directory(currentPath).resolveSymbolicLinksSync();
    for (var dir = file.parent; dir.path != dir.parent.path; dir = dir.parent) {
      if (dir.existsSync() && dir.resolveSymbolicLinksSync() == project) {
        path = '$root${path.substring(toPosix(dir.path).length)}';
        break;
      }
    }
    if (!path.startsWith('$root/')) return null;
  }
  path = path.substring(root.length + 1);
  final segments = <String>[];
  for (final segment in path.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment != '..') {
      segments.add(segment);
    } else if (segments.isEmpty) {
      return null;
    } else {
      segments.removeLast();
    }
  }
  return segments.join('/');
}

/// Whether [dartFiles], given no pattern, finds the Dart file at [relative], a
/// path from [currentPath] as [projectRelative] returns it.
///
/// Decided from the path, so a buffer not saved yet gets the answer its file
/// will get (`--stdin`). The rules are the walk's: under a standard directory
/// or one of the [members], with only a standard directory below each folder
/// that holds a `pubspec.yaml` (#152), or matched by [includeFiles]; with no
/// hidden directory, no package `build/` and no link on the way.
bool walks(
  String currentPath,
  String relative, {
  List<String> includeFiles = const [],
  List<String> members = const [],
}) {
  final segments = relative.split('/');
  // Whether the walk goes on from the [from]th folder of the path to the file:
  // a package's root enters its standard directories alone.
  bool entered(int from) {
    for (var i = from; i < segments.length; i++) {
      final dir = segments.take(i).join('/');
      if (File('$currentPath/$dir/pubspec.yaml').existsSync() &&
          !standardDirectories.contains(segments[i])) {
        return false;
      }
    }
    return true;
  }

  final scanned = standardDirectories.contains(segments.first) && entered(1) ||
      members.any((member) =>
          relative.startsWith('$member/') &&
          entered(member.split('/').length)) ||
      compilePatterns(includeFiles, 'include_files entry')
          .any((m) => m.hasMatch('/$relative'));
  return scanned &&
      relative.endsWith('.dart') &&
      reaches(currentPath, relative);
}

/// Whether the walk can get to [relative], a path from [currentPath], at all:
/// no hidden directory, no package `build/` and no link on the way. `--move`
/// asks it of `<to>`, which a link sent out of the project (#144).
bool reaches(String currentPath, String relative) {
  final segments = relative.split('/');
  var path = currentPath;
  for (final (index, segment) in segments.indexed) {
    final isDirectory = index < segments.length - 1;
    if (isDirectory &&
        (segment.startsWith('.') ||
            segment == 'build' && File('$path/pubspec.yaml').existsSync())) {
      return false;
    }
    path = '$path/$segment';
    if (FileSystemEntity.isLinkSync(path)) return false;
  }
  return true;
}

/// Every file called [name] under `<currentPath>/<dir>`, found by the walk
/// [dartFiles] uses, though into every folder of a sub-package — so no link is
/// followed, and hidden directories and a package's `build/` output are
/// skipped. The report finds sub-package
/// pubspecs with it: a walk of its own that followed links went through a
/// Flutter app's `.plugin_symlinks/` into the pub cache.
List<File> filesNamed(String currentPath, String dir, String name) => [
      for (final entity in _readDir(currentPath, dir))
        if (entity is File && _baseName(entity.path) == name) entity,
    ];

/// Writes [text] over [file], keeping the byte order mark it opened with —
/// `readAsStringSync` drops one, and the first line showed up in the diff for
/// no visible reason (#54).
///
/// Opening for a write empties the file, so a write that fails partway — a
/// full disk — left it truncated, and the original was gone (#62). The old
/// bytes go back before the error does.
///
/// A link is refused: it can lead out of the project, which is never written.
void rewrite(File file, String text) {
  if (FileSystemEntity.isLinkSync(file.path)) {
    throw FileSystemException('it is a link', file.path);
  }
  final before = file.readAsBytesSync();
  try {
    file.writeAsStringSync('${byteOrderMark(before)}$text');
  } on FileSystemException {
    try {
      file.writeAsBytesSync(before);
    } on FileSystemException {
      // The caller reports the first failure; there is nothing left to try.
    }
    rethrow;
  }
}

/// `'\uFEFF'` when [bytes] open with a UTF-8 byte order mark, else `''`: the
/// mark `readAsStringSync` drops and [rewrite] puts back.
String byteOrderMark(List<int> bytes) => bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF
    ? '\uFEFF'
    : '';

/// [path] with Windows separators rewritten as `/`.
///
/// Patterns are written with forward slashes — the README, the help text and
/// every example use them — but `Directory.listSync` hands back `\` on
/// Windows, so `lib/src/` matched nothing there. Normalising the path, not the
/// pattern, keeps one pattern working on every platform.
String toPosix(String path) => path.replaceAll('\\', '/');

/// Compiles [patterns] as regular expressions, up front.
///
/// Compiling early means a malformed pattern fails with a message naming it
/// and [label], instead of a raw `RegExp` error thrown mid-scan — and means
/// each pattern is compiled once rather than once per file. Throws a
/// [FormatException]; callers report it and exit.
List<RegExp> compilePatterns(Iterable<String> patterns, String label) {
  final matchers = <RegExp>[];
  for (final pattern in patterns) {
    try {
      matchers.add(RegExp(pattern));
    } on FormatException catch (e) {
      throw FormatException('invalid $label "$pattern": ${e.message}');
    }
  }
  return matchers;
}

/// Every entity under `<currentPath>/<name>`, walked without following links.
///
/// `listSync(recursive: true)` follows links by default, and a Flutter app
/// under `packages/` carries links into the pub cache:
/// `windows/flutter/ephemeral/.plugin_symlinks/` and `ios/.symlinks/plugins/`
/// point at every plugin's own `lib/`. The sorter used to walk through them
/// and rewrite plugin sources that belong to no project at all. A link is now
/// never entered — and a link to a file is a [Link], not a [File], so it is
/// never sorted either.
///
/// Hidden directories (`.dart_tool/`, `.symlinks/`) and a package's `build/`
/// output are generated, so they are pruned too — `build/` only where it sits
/// beside a `pubspec.yaml`, since `lib/src/build/` is ordinary source.
///
/// Given [enter], a folder that holds a `pubspec.yaml`, [name] too, yields
/// only the folders [enter] names, and what is under them.
List<FileSystemEntity> _readDir(
  String currentPath,
  String name, {
  List<String>? enter,
}) {
  // A member's `packages/core` spelt as listing spells it, so a file another
  // walk finds too is one key, sorted once (#79).
  final root =
      Directory('$currentPath/${name.replaceAll('/', Platform.pathSeparator)}');
  // A linked `lib/` or `packages/` leads out of the project as surely as a link
  // below it does (#69).
  if (!root.existsSync() || FileSystemEntity.isLinkSync(root.path)) return [];

  final found = <FileSystemEntity>[];
  void walk(Directory directory) {
    final children = directory.listSync(followLinks: false);
    final isPackageRoot =
        children.any((e) => e is File && _baseName(e.path) == 'pubspec.yaml');
    for (final child in children) {
      if (enter != null &&
          isPackageRoot &&
          !(child is Directory && enter.contains(_baseName(child.path)))) {
        continue;
      }
      if (child is! Directory) {
        found.add(child);
        continue;
      }
      final base = _baseName(child.path);
      if (base.startsWith('.') || (isPackageRoot && base == 'build')) continue;
      found.add(child);
      walk(child);
    }
  }

  walk(root);
  return found;
}

/// The last segment of [path], on either separator.
String _baseName(String path) => toPosix(path).split('/').last;
