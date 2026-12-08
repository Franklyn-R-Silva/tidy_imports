/// Packages a project declares and, by design, never imports.
///
/// `flutter create` adds `cupertino_icons` to every app: it ships a font, and
/// nothing ever says `import 'package:cupertino_icons/…'`. Flagging it would
/// make the check wrong on the first project anyone runs it on.
const usedWithoutImport = {'cupertino_icons'};

/// What the package's own directives say about its `pubspec.yaml`.
class DependencyAudit {
  /// Declared under `dependencies:` and named by no directive anywhere in the
  /// package. Sorted.
  final List<String> unused;

  /// Package -> the `lib/`, `bin/` or `hook/` files that import it while it is
  /// declared only under `dev_dependencies:`. Sorted by package, then file.
  ///
  /// It compiles in the package itself, which is what makes it easy to miss:
  /// the root package resolves its dev dependencies. Pub never resolves them
  /// for a package that depends on this one, so that package cannot build.
  /// For an app ([isAppPackage]) only `lib/` counts: nobody depends on one,
  /// but a Flutter release build leaves dev-dependency plugins out.
  final Map<String, List<String>> devOnly;

  /// Package -> the files under `test/`, `tool/`, `example/`, `benchmark/` or
  /// `integration_test/` that import it while it is declared under
  /// `dependencies:` and no other file imports it. Sorted by package, then
  /// file. Always empty for an app ([isAppPackage]): nobody depends on one.
  ///
  /// Every package that depends on this one resolves it for nothing, and its
  /// version constraint narrows their solve. It belongs in `dev_dependencies:`.
  final Map<String, List<String>> testOnly;

  const DependencyAudit(this.unused, this.devOnly, [this.testOnly = const {}]);

  /// What fails `--report --exit-if-changed`: each dev-only package, once,
  /// however many files import it. That one breaks every consumer and is
  /// almost never wrong.
  ///
  /// An unused dependency is a warning, not a finding: a font, a platform
  /// plugin or a code generator is used without any import, so the check is
  /// wrong about it often enough that failing a build on it would be the tool
  /// crying wolf. A test-only one is a warning too: it costs consumers a
  /// download and a narrower solve, but it breaks nobody.
  int get findings => devOnly.length;

  /// The audit as a JSON-ready map.
  Map<String, Object?> toJson() => {
        'unused': unused,
        'devOnly': _byPackage(devOnly),
        'testOnly': _byPackage(testOnly),
      };

  static List<Map<String, Object>> _byPackage(
    Map<String, List<String>> files,
  ) =>
      [
        for (final entry in files.entries)
          {'package': entry.key, 'files': entry.value},
      ];
}

/// Checks the `dependencies:` and `dev_dependencies:` of [pubspec] against
/// the URIs in [directivesByFile] — project-relative path to every URI the
/// file's `import`, `export` and `part` directives name.
///
/// A dependency nothing imports is [DependencyAudit.unused]; one only tests
/// and tools import is [DependencyAudit.testOnly], unless the package is an
/// app ([isAppPackage]).
///
/// Files under one of [otherPackages] — directories with a pubspec of their
/// own, like `packages/core` or an `example/` app — answer to that pubspec,
/// not this one, and are left out. An entry that is an SDK package
/// (`flutter: {sdk: flutter}`), one of [usedWithoutImport], or listed in
/// [ignored] is never reported: assets, fonts, code generators and platform
/// plugins are used without a Dart import, and this reads only imports.
///
/// A package imported but declared nowhere is not reported either — the
/// analyzer's `depend_on_referenced_packages` already says that, with a fix.
DependencyAudit auditDependencies(
  Map<Object?, Object?> pubspec, {
  required Map<String, List<String>> directivesByFile,
  Iterable<String> ignored = const [],
  Iterable<String> otherPackages = const [],
}) {
  final self = pubspec['name'];
  final dependencies = _section(pubspec['dependencies']);
  final devDependencies = _section(pubspec['dev_dependencies']);
  // `flutter: generate: true` has `flutter gen-l10n` write the code that
  // imports `intl`, which it requires as a dependency, into the package's
  // source (#323). A checkout where it has not run yet has none of it.
  final flutter = pubspec['flutter'];
  final generatesL10n = flutter is Map && flutter['generate'] == true;
  final exempt = {
    ...usedWithoutImport,
    ...ignored,
    if (generatesL10n) 'intl',
  };
  final foreign = [for (final dir in otherPackages) '$dir/'];
  final isApp = isAppPackage(pubspec, directivesByFile.keys);

  final imported = <String>{};
  final runtimeImports = <String>{};
  final devOnly = <String, Set<String>>{};
  // Package -> the test and tool files that import it.
  final testImports = <String, Set<String>>{};
  for (final entry in directivesByFile.entries) {
    final file = entry.key;
    if (foreign.any(file.startsWith)) continue;
    // What runs for the packages that depend on this one: its library, its
    // executables, and its build hooks. Nobody depends on an app, but its
    // release build drops dev-dependency plugins, so its lib/ counts (#335).
    final shipped = file.startsWith('lib/') ||
        !isApp && (file.startsWith('bin/') || file.startsWith('hook/'));
    // What only development runs. Anything else — web/, a top-level src/ —
    // may be the app's runtime, so its imports are never test-only (#86).
    final devTime = const [
      'test/',
      'tool/',
      'example/',
      'benchmark/',
      'integration_test/',
    ].any(file.startsWith);

    for (final uri in entry.value) {
      final package = _packageOf(uri);
      if (package == null || package == self) continue;
      imported.add(package);
      if (devTime) {
        testImports.putIfAbsent(package, () => {}).add(file);
      } else {
        runtimeImports.add(package);
      }
      if (shipped &&
          devDependencies.containsKey(package) &&
          !dependencies.containsKey(package) &&
          !exempt.contains(package)) {
        devOnly.putIfAbsent(package, () => {}).add(file);
      }
    }
  }

  final audited = [
    for (final entry in dependencies.entries)
      if (!exempt.contains(entry.key) && !_isSdk(entry.value)) entry.key,
  ];
  final unused = [
    for (final package in audited)
      if (!imported.contains(package)) package,
  ]..sort();
  // Nobody depends on an app, so nobody resolves its dependencies for nothing.
  final testOnly = {
    if (!isApp)
      for (final package in audited)
        if (imported.contains(package) && !runtimeImports.contains(package))
          package: testImports[package]!,
  };

  return DependencyAudit(unused, _sorted(devOnly), _sorted(testOnly));
}

/// Whether the package with [pubspec] and the project-relative [files] is an
/// app rather than a library: `flutter create` writes `publish_to: none`, and
/// an app has `lib/main.dart`.
bool isAppPackage(Map<Object?, Object?> pubspec, Iterable<String> files) =>
    '${pubspec['publish_to']}' == 'none' || files.contains('lib/main.dart');

/// [files] sorted by package, then file.
Map<String, List<String>> _sorted(Map<String, Set<String>> files) => {
      for (final package in files.keys.toList()..sort())
        package: files[package]!.toList()..sort(),
    };

/// A dependency section as name -> declaration, or empty when it is missing
/// or not a map.
Map<String, Object?> _section(Object? section) => section is Map
    ? {for (final entry in section.entries) '${entry.key}': entry.value}
    : const {};

/// Whether a declaration is `sdk: …` — `flutter`, `flutter_localizations`,
/// `flutter_test`: part of the SDK, and some are used without an import.
bool _isSdk(Object? declaration) =>
    declaration is Map && declaration.containsKey('sdk');

/// The package a `package:` [uri] names, or null for any other URI.
String? _packageOf(String uri) {
  if (!uri.startsWith('package:')) return null;
  final slash = uri.indexOf('/');
  return slash <= 'package:'.length
      ? null
      : uri.substring('package:'.length, slash);
}
