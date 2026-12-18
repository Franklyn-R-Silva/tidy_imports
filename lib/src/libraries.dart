// Dart imports:
import 'dart:convert';

// Project imports:
import 'declarations.dart';
import 'sort.dart';

/// Where a package of a `package_config.json` lives: its [root] folder, and
/// the [lib] folder its `package:` URIs start in. Both are `/`-separated, with
/// no `/` at the end.
typedef PackageRoot = ({String root, String lib});

/// The packages of the `package_config.json` text [configJson], by name (#313),
/// with each `rootUri` resolved against [base], the folder the file is in
/// (`Uri.directory(folder)`), and each `packageUri` against that. Null when the
/// text is not a package config, so no package can be read from it.
///
/// A relative or absolute `rootUri` and a Windows drive letter are read as
/// `pub` writes them; [windows] says which kind of path [base] is. An entry
/// that is no map, or has no name or `rootUri`, is skipped.
Map<String, PackageRoot>? packageRoots(
  String configJson,
  Uri base, {
  bool windows = false,
}) {
  final Object? json;
  try {
    json = jsonDecode(configJson);
  } on FormatException {
    return null;
  }
  final packages = json is Map ? json['packages'] : null;
  if (packages is! List) return null;

  String path(Uri uri) => uri
      .toFilePath(windows: windows)
      .replaceAll(r'\', '/')
      .replaceFirst(RegExp(r'/$'), '');
  final roots = <String, PackageRoot>{};
  for (final package in packages) {
    if (package is! Map) continue;
    final name = package['name'];
    final root = package['rootUri'];
    final lib = package['packageUri'];
    if (name is! String || root is! String) continue;
    try {
      final folder = base.resolve(root.endsWith('/') ? root : '$root/');
      roots[name] = (
        root: path(folder),
        lib: path(folder.resolve(lib is String ? lib : '')),
      );
    } on FormatException {
      // A rootUri that is no URI: the package is left out.
    } on UnsupportedError {
      // A URI that is no path on this system, such as `http:`.
    }
  }
  return roots;
}

/// The libraries of the Dart SDK that `dart` runs on the VM, from the text of
/// its `lib/libraries.json` (#313): [paths] holds each one, a private one
/// (`dart:_http`) too since a public library exports from it, as `dart:<name>`
/// to its file under the SDK's `lib/`, and [answers] holds the ones code can
/// import and that need an import: no private library, none of the VM's own
/// (`dart:vmservice_io`), no `dart:core`. Null when the text is not that file.
///
/// The `vm` platform lists its own libraries and `include`s the ones another
/// platform lists, `vm_common` since SDK 3.13; SDK 3.0 lists them all in `vm`.
({Map<String, String> paths, List<String> answers})? sdkLibraries(
  String librariesJson,
) {
  final Object? json;
  try {
    json = jsonDecode(librariesJson);
  } on FormatException {
    return null;
  }
  if (json is! Map || json['vm'] is! Map) return null;
  final platforms = json;

  final paths = <String, String>{};
  final seen = <String>{};
  void collect(String platform) {
    final entry = platforms[platform];
    if (entry is! Map || !seen.add(platform)) return;
    if (entry['include'] case final List<Object?> included) {
      for (final include in included) {
        if (include is Map && include['target'] is String) {
          collect(include['target'] as String);
        }
      }
    }
    if (entry['libraries'] case final Map<Object?, Object?> libraries) {
      for (final MapEntry(key: name, value: library) in libraries.entries) {
        if (name is String && library is Map && library['uri'] is String) {
          paths['dart:$name'] = library['uri'] as String;
        }
      }
    }
  }

  collect('vm');
  return (
    paths: paths,
    answers: [
      for (final MapEntry(key: uri, value: path) in paths.entries)
        // What lives in `_internal/` is the VM's own: `dart:vmservice_io`
        // declares a `main`, and no program may import it.
        if (!uri.startsWith('dart:_') &&
            uri != 'dart:core' &&
            !path.startsWith('_internal/'))
          uri,
    ]..sort(),
  );
}

/// The file the URI [uri] in the file [from] means, a path as the others
/// here: a `dart:` library in [sdk] (what [sdkLibraries] gives, with each path
/// made whole), a `package:` URI in [packages], package name to its `lib/`
/// folder, and any other relative to [from]'s folder. Null for what none of
/// them holds, such as a URI on the web, a package that is not there or a path
/// that climbs out of the root.
///
/// shortcut: a `%20` is not decoded, which the project's own resolver does;
/// decode it if a package names a file with a space in it.
String? resolveLibrary(
  String uri, {
  required String from,
  required Map<String, String> packages,
  required Map<String, String> sdk,
}) {
  if (uri.startsWith('dart:')) return sdk[uri];
  final String base;
  final String rest;
  if (uri.startsWith('package:')) {
    final slash = uri.indexOf('/');
    final lib = slash < 0 ? null : packages[uri.substring(8, slash)];
    if (lib == null) return null;
    base = lib;
    rest = uri.substring(slash + 1);
  } else if (_scheme.hasMatch(uri) || uri.startsWith('/')) {
    return null;
  } else {
    base = from.substring(0, from.lastIndexOf('/'));
    rest = uri;
  }
  final parts = base.split('/');
  for (final segment in rest.split('/')) {
    if (segment == '.' || segment.isEmpty) continue;
    if (segment != '..') {
      parts.add(segment);
    } else if (parts.length > 1) {
      parts.removeLast();
    } else {
      return null;
    }
  }
  return parts.join('/');
}

final _scheme = RegExp(r'^[a-zA-Z][\w+.-]*:');

/// The library of the package [package] that a `package:` line should name,
/// from the [uris] of its public libraries that reach a name (#313): the one
/// named like the package (`package:http/http.dart`) when it is there, else the
/// one with the shortest URI, the first in alphabetical order on a tie.
String pickLibrary(String package, List<String> uris) {
  final own = 'package:$package/$package.dart';
  if (uris.contains(own)) return own;
  return ([...uris]..sort((a, b) =>
          a.length != b.length ? a.length.compareTo(b.length) : a.compareTo(b)))
      .first;
}

/// What the library [LibraryReader.reach] knows of one file. The directives
/// do not depend on the name it looks for; the declarations do, for they are
/// read only from a file whose text holds the name.
class _Facts {
  _Facts(this.stamp, this.isPart, this.parts, this.directives);

  final Object stamp;
  final bool isPart;
  final List<String> parts;
  final List<String> directives;

  /// Read once, the first time the file's text holds a name asked for.
  List<Declaration>? declarations;

  /// The names the file's text did not hold, so it declares none of them.
  final without = <String>{};
}

/// Reads Dart files for the names their library gives (#313), and keeps what
/// it read: a file is read again only when its [stamp] changes, or for a name
/// it was not asked for before. Meant to live as long as the program does, a
/// server's too.
///
/// A file whose text does not hold the name is not scanned: reading the
/// declarations of every file of a Flutter app took five seconds of seven.
///
/// It touches no file itself: [read] gives the lines of one, null when it
/// cannot be read, and [stamp] says whether it is the same file as last time
/// (its modified time and size, say), null when it is not there.
///
/// shortcut: an edit that keeps the stamp is not seen, such as one in the
/// same second that keeps the size; compare a hash of the file if a user runs
/// into it. Nor is the text kept: a name asked for the first time reads again
/// the files that did not hold the ones before it; keep the text if that is
/// slow.
class LibraryReader {
  LibraryReader({required this.read, required this.stamp});

  final List<String>? Function(String path) read;
  final Object? Function(String path) stamp;

  /// The files [read] could not read since this was last cleared, for the
  /// caller to say. A file that is not there is no failure.
  final unreadable = <String>{};

  final _cache = <String, _Facts>{};

  /// What the file at [path] says, with its declarations when its text holds
  /// [name].
  _Facts? _facts(String path, String name) {
    final stamp = this.stamp(path);
    if (stamp == null) return null;
    var facts = _cache[path];
    if (facts != null && facts.stamp != stamp) facts = null;
    if (facts != null &&
        (facts.declarations != null || facts.without.contains(name))) {
      return facts;
    }
    final lines = read(path);
    if (lines == null) {
      unreadable.add(path);
      _cache.remove(path);
      return null;
    }
    if (facts == null) {
      // Dart allows no directive below a declaration: what is above the first
      // one is all that [exportUris] and [partUris] would read.
      final head = directiveHead(lines);
      facts = _cache[path] =
          _Facts(stamp, head.isPart, partUris(head.lines), head.lines);
    }
    if (lines.any((line) => line.contains(name))) {
      facts.declarations = topLevelDeclarations(lines).declarations;
    } else {
      facts.without.add(name);
    }
    return facts;
  }

  /// The file that declares [name], and the declaration, for the library at
  /// [library] to give: one of its own, one in its parts, or one an `export`
  /// of it passes on, through other libraries, in other packages and in the
  /// SDK too. [resolve] says which file a URI in a file means, null for none
  /// that can be read. Null when the library gives no such name, or is a part.
  ///
  /// A `show` or a `hide` is respected, and a loop of exports is cut.
  ({String file, Declaration declaration})? reach(
    String library,
    String name,
    String? Function(String from, String uri) resolve,
  ) =>
      _reach(library, name, resolve, {});

  ({String file, Declaration declaration})? _reach(
    String library,
    String name,
    String? Function(String from, String uri) resolve,
    Set<String> seen,
  ) {
    if (!seen.add(library)) return null;
    final facts = _facts(library, name);
    if (facts == null || facts.isPart) return null;
    for (final declaration in facts.declarations ?? const <Declaration>[]) {
      if (declaration.name == name) {
        return (file: library, declaration: declaration);
      }
    }
    for (final uri in facts.parts) {
      final part = resolve(library, uri);
      if (part == null) continue;
      for (final declaration
          in _facts(part, name)?.declarations ?? const <Declaration>[]) {
        if (declaration.name == name) {
          return (file: part, declaration: declaration);
        }
      }
    }
    for (final uri in exportUris(facts.directives, name)) {
      final target = resolve(library, uri);
      if (target == null) continue;
      if (_reach(target, name, resolve, seen) case final found?) return found;
    }
    return null;
  }
}
