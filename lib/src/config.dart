// Dart imports:
import 'dart:io';

// Package imports:
import 'package:yaml/yaml.dart';

// Project imports:
import 'package:tidy_imports/src/edit_distance.dart';
import 'package:tidy_imports/src/files.dart' show compilePatterns;

/// Every key the reader below understands.
///
/// Anything else in a config file is a typo, or an option from a version the
/// user is not running. Either way they meant something by it, and dropping it
/// without a word is how a config ends up describing a run that never happened.
/// **Adding an option means adding it here too** — the test
/// `every option the reader supports passes without a word` fails when the two
/// drift apart.
const _knownKeys = {
  'emojis',
  'comments',
  'blank_lines',
  'sort_pubspec',
  'group_project_by_folder',
  'group_project_by_folder_depth',
  'separate_relative_imports',
  'test_imports',
  'test_import_prefixes',
  'ignored_files',
  'include_files',
  'ignored_dependencies',
  'report_roots',
  'feature_depth',
  'shared_folder',
  'feature_notes',
  'forbidden_imports',
  'tiers',
  'sort_exports',
  'remove_duplicates',
  'remove_unused',
  'flat',
  'relative_imports',
  'package_imports',
  'rewrite_exports',
  'attach_comments',
};

/// The known key [name] was probably meant to be, or null when nothing is
/// close enough to guess.
///
/// Two edits is the ceiling: it catches the plausible slips (`sort_export`,
/// `ignored_file`, `emoji`) without turning an unrelated word into a confident
/// wrong suggestion, which reads as the tool misunderstanding the file.
String? _closestKey(String name, [Set<String> keys = _knownKeys]) {
  String? closest;
  var best = 3;
  for (final key in keys) {
    final distance = editDistance(name, key);
    if (distance < best) {
      best = distance;
      closest = key;
    }
  }
  return closest;
}

/// A user-defined import tier that sits between generic `package:` imports
/// and project imports. See issue import_sorter#81.
class CustomTier {
  /// The comment label written above the group (without a leading `//`).
  final String name;

  /// Substring matched against an import line to assign it to this tier.
  /// For example `package:ptp_shared` groups all imports from that package.
  final String pattern;

  const CustomTier(this.name, this.pattern);
}

/// A `forbidden_imports` rule for `--report`: a file whose path matches [from]
/// must not import, export or `part` a file whose path matches [to].
///
/// Both are regular expressions on the project-relative path with a leading
/// slash (`/lib/domain/user.dart`), the path `ignored_files` sees.
class ForbiddenImport {
  /// The importing files the rule applies to.
  final String from;

  /// The files they must not import.
  final String to;

  const ForbiddenImport(this.from, this.to);

  /// [from] and [to] compiled, the pair `ImportGraph.forbidden` takes. Throws
  /// a [FormatException] that names a pattern that is not a regular
  /// expression.
  (RegExp, RegExp) compile() {
    final [importer, target] =
        compilePatterns([from, to], 'forbidden_imports pattern');
    return (importer, target);
  }
}

/// Resolved configuration for a tidy_imports run.
///
/// Configuration is read from `tidy_imports.yaml` at the project root if it
/// exists (issue import_sorter#67), otherwise from the `tidy_imports:` block
/// in `pubspec.yaml`. Command-line flags take precedence over both.
class TidyConfig {
  /// File-name prefixes treated as test doubles when [testImports] is on.
  static const defaultTestImportPrefixes = ['fake_', 'mock_'];

  final bool emojis;
  final bool noComments;
  final bool noBlankLines;
  final bool sortPubspec;
  final bool groupProjectByFolder;

  /// Whether a blank line separates the `package:<self>/…` and relative halves
  /// of the project group.
  ///
  /// **On by default.** It is not a matter of taste: since 3.13 `dart format`
  /// inserts that blank line itself, so with this off the two tools undo each
  /// other's work on every single run (issue #1). Under `blank_lines: false` it
  /// is suppressed anyway.
  final bool separateRelativeImports;
  final bool testImports;
  final List<String> testImportPrefixes;
  final List<String> ignoredFiles;

  /// Additional Dart files to discover, as regexes on project-relative paths
  /// with a leading slash. Extends the standard directories; exclusions win.
  final List<String> includeFiles;
  final List<CustomTier> customTiers;

  /// Extra entry points for `--report`, as regular expressions matched against
  /// the project-relative path (`/lib/app/bootstrap.dart`). An entry point is
  /// unreferenced by definition, so anything the report cannot recognise on
  /// its own — a file run with `dart run lib/tool.dart`, a flavour main in a
  /// subfolder — is declared here rather than reported forever.
  final List<String> reportRoots;

  /// Dependencies `--report` never calls unused, dev-only or test-only:
  /// packages used without a Dart import — a font, a code generator, a
  /// platform plugin — that the check cannot see being used.
  final List<String> ignoredDependencies;

  /// How many folders under `lib/` make a feature in `--report`'s coupling
  /// metrics — `lib/src/` looked through. 1 splits `lib/auth` from
  /// `lib/core`; the common `lib/features/<name>/` layout wants 2.
  final int featureDepth;

  /// The folder `--report` suggests for a file that several features import
  /// (`lib/core`), or null: such a file is then only named (#139).
  final String? sharedFolder;

  /// A one-line description of each feature, by its path from the project
  /// root as `--map` names it (`lib/features/cart`), which `--map` prints
  /// under the feature (#301). Written by the team or an agent; tidy_imports
  /// only prints it.
  final Map<String, String> featureNotes;

  /// Imports `--report` lists as findings: architecture boundaries such as
  /// "`domain/` does not import `data/`".
  final List<ForbiddenImport> forbiddenImports;

  /// Whether `export` directives are sorted into their own block. Opt-in: on
  /// by default it would rewrite the barrel file of every existing project.
  final bool sortExports;

  /// Whether a directive written identically twice is folded into one.
  /// Opt-in: removing a line is not something a sorter should do uninvited.
  final bool removeDuplicates;

  /// Whether `dart fix --apply --code=unused_import` runs before sorting.
  /// Opt-in for the same reason, and because it costs an analyzer pass.
  final bool removeUnused;

  /// Whether the groups are dropped for one alphabetical run per section —
  /// the shape the `directives_ordering` lint expects. Opt-in: it throws away
  /// the group comments that are this tool's most recognisable output.
  final bool flat;

  /// Whether a `//` comment written directly above a directive moves with it.
  /// Opt-in: it changes where existing comments end up, and the note above the
  /// first directive is a file header in either case.
  final bool attachComments;

  /// Whether `package:<self>/…` imports are rewritten as relative paths,
  /// matching the `prefer_relative_imports` lint. Opt-in, and the opposite of
  /// what `always_use_package_imports` wants — the two lints disagree, so the
  /// choice has to be the user's.
  final bool relativeImports;

  /// Whether relative imports under `lib/` are rewritten as
  /// `package:<self>/…`, matching the `always_use_package_imports` lint — the
  /// opposite of [relativeImports]. Opt-in; the two are never both on, and a
  /// config asking for both gets neither, with an issue saying why.
  final bool packageImports;

  /// Whether [relativeImports] and [packageImports] rewrite the `export`
  /// directives [sortExports] moves too. On by default, as they always did;
  /// off, an export keeps its URI, which neither lint reads.
  final bool rewriteExports;

  /// How many folder segments — counted after the package root — the project
  /// group is broken up by. 0 keeps the whole path, which is the original
  /// behaviour of [groupProjectByFolder]. Any value above 0 also switches
  /// that grouping on, since setting a depth is asking for it.
  final int groupProjectByFolderDepth;

  /// Every problem found while reading the configuration, as a sentence ready
  /// to print.
  ///
  /// Configuration failures used to be invisible: a file in the wrong shape,
  /// or a key with a typo in it, was read, discarded and replaced by defaults
  /// without a word — the run looked successful and did the opposite of what
  /// the file said. These are what make that audible. `lib/` still prints
  /// nothing; `bin/` decides whether they are warnings or, under
  /// `--strict-config`, errors.
  final List<String> issues;

  const TidyConfig({
    required this.emojis,
    required this.noComments,
    required this.noBlankLines,
    required this.sortPubspec,
    required this.groupProjectByFolder,
    required this.ignoredFiles,
    required this.customTiers,
    this.includeFiles = const [],
    this.separateRelativeImports = true,
    this.testImports = false,
    this.testImportPrefixes = defaultTestImportPrefixes,
    this.sortExports = false,
    this.groupProjectByFolderDepth = 0,
    this.removeDuplicates = false,
    this.removeUnused = false,
    this.flat = false,
    this.relativeImports = false,
    this.packageImports = false,
    this.rewriteExports = true,
    this.reportRoots = const [],
    this.ignoredDependencies = const [],
    this.featureDepth = 1,
    this.sharedFolder,
    this.featureNotes = const {},
    this.forbiddenImports = const [],
    this.attachComments = false,
    this.issues = const [],
  });

  /// Loads configuration, preferring `tidy_imports.yaml` over the
  /// `tidy_imports:` block in `pubspec.yaml`.
  ///
  /// A standalone file that does not parse — or cannot be read — is an issue
  /// like any other, not an exception. Everything else about a broken config
  /// is reported as a sentence and then survived; the one shape that threw
  /// instead was the loudest of them, a five-line YAML stack trace for a
  /// missing colon.
  factory TidyConfig.load(String currentPath, YamlMap pubspecYaml) {
    final standaloneFile = File('$currentPath/tidy_imports.yaml');
    if (standaloneFile.existsSync()) {
      final dynamic parsed;
      try {
        parsed = loadYaml(standaloneFile.readAsStringSync());
      } on Object catch (error) {
        return TidyConfig.fromYaml(null, [
          'tidy_imports.yaml '
              '${error is FileSystemException ? 'could not be read' : 'is not valid YAML'}'
              ' — ${briefly(error)} Using the defaults.',
        ]);
      }
      return TidyConfig.fromStandalone(parsed);
    }
    // An empty key read as no config at all, in silence; often its options
    // lost their indentation and sit at the top level, configuring nothing
    // (#154).
    if (pubspecYaml.containsKey('tidy_imports') &&
        pubspecYaml['tidy_imports'] == null) {
      final stray = [
        for (final key in pubspecYaml.keys)
          if (_knownKeys.contains('$key')) '`$key`',
      ];
      final fix = stray.isEmpty
          ? 'Put the options under it, or remove the key.'
          : 'Indent under it the options at the top level of pubspec.yaml, '
              'where nothing reads them: ${stray.join(', ')}.';
      return TidyConfig.fromYaml(null, [
        '`tidy_imports:` in pubspec.yaml is empty, so the defaults apply. $fix',
      ]);
    }
    return TidyConfig.fromYaml(pubspecYaml['tidy_imports']);
  }

  /// Builds a config from the parsed contents of a standalone
  /// `tidy_imports.yaml`.
  ///
  /// The two config locations take the same options but not the same shape:
  /// in `pubspec.yaml` they live under a `tidy_imports:` key, which
  /// [TidyConfig.load] unwraps by reading that key; in a standalone file they
  /// are the document. Writing the pubspec shape in the standalone file is the
  /// easy mistake, and it used to be a silent one — every option ended up one
  /// level below where it was read, so the file parsed, configured nothing,
  /// and the run fell back to defaults without a word. The envelope is
  /// accepted here, and reported.
  factory TidyConfig.fromStandalone(dynamic yaml) {
    if (yaml is YamlMap &&
        yaml.length == 1 &&
        yaml['tidy_imports'] is YamlMap) {
      return TidyConfig.fromYaml(yaml['tidy_imports'], [
        'tidy_imports.yaml wraps its options in a `tidy_imports:` key. That '
            'shape belongs in pubspec.yaml — in a standalone file the options '
            'are the document. Reading them from inside the key; move them to '
            'the top level to silence this.',
      ]);
    }
    return TidyConfig.fromYaml(yaml);
  }

  /// Builds a config from a parsed YAML node, applying defaults for anything
  /// missing. A `null` node yields all defaults.
  ///
  /// [priorIssues] carries anything the caller already found about the file
  /// as a whole, so a single config produces a single list.
  factory TidyConfig.fromYaml(dynamic config, [List<String>? priorIssues]) {
    final issues = [...?priorIssues];

    if (config == null) {
      return TidyConfig(
        emojis: false,
        noComments: false,
        noBlankLines: false,
        sortPubspec: false,
        groupProjectByFolder: false,
        ignoredFiles: const [],
        customTiers: const [],
        issues: issues,
      );
    }

    if (config is! YamlMap) {
      issues.add(
        'the tidy_imports configuration is not a map of options — it reads as '
        '${config.runtimeType}. Ignoring it and using the defaults.',
      );
      return TidyConfig(
        emojis: false,
        noComments: false,
        noBlankLines: false,
        sortPubspec: false,
        groupProjectByFolder: false,
        ignoredFiles: const [],
        customTiers: const [],
        issues: issues,
      );
    }

    for (final key in config.keys) {
      final name = '$key';
      if (_knownKeys.contains(name)) continue;
      final closest = _closestKey(name);
      issues.add(
        closest == null
            ? 'unknown option `$name` in the tidy_imports configuration. It is '
                'being ignored.'
            : 'unknown option `$name` in the tidy_imports configuration. Did '
                'you mean `$closest`? It is being ignored.',
      );
    }

    final comments = _readBool(config, 'comments', issues);
    final blankLines = _readBool(config, 'blank_lines', issues);
    // Every file name starts with a blank prefix, so it took them all (#113).
    final testPrefixes = _readStrings(config, 'test_import_prefixes', issues,
        blank: 'every file name starts with');

    // Each one undoes the other on every run, so honouring both is honouring
    // neither — and picking one would be guessing which the user meant.
    var relativeImports =
        _readBool(config, 'relative_imports', issues) ?? false;
    var packageImports = _readBool(config, 'package_imports', issues) ?? false;
    if (relativeImports && packageImports) {
      issues.add(
        '`relative_imports` and `package_imports` are both on, and they '
        'rewrite in opposite directions. Neither is applied — keep the one '
        'your lints ask for (`dart run tidy_imports --doctor` says which).',
      );
      relativeImports = packageImports = false;
    }

    return TidyConfig(
      emojis: _readBool(config, 'emojis', issues) ?? false,
      noComments: comments == null ? false : !comments,
      noBlankLines: blankLines == null ? false : !blankLines,
      sortPubspec: _readBool(config, 'sort_pubspec', issues) ?? false,
      groupProjectByFolder:
          _readBool(config, 'group_project_by_folder', issues) ?? false,
      separateRelativeImports:
          _readBool(config, 'separate_relative_imports', issues) ?? true,
      testImports: _readBool(config, 'test_imports', issues) ?? false,
      testImportPrefixes:
          testPrefixes.isEmpty ? defaultTestImportPrefixes : testPrefixes,
      // A blank regex matches every path: it ignored, included or rooted
      // every file, without a word (#156).
      ignoredFiles: _readStrings(config, 'ignored_files', issues,
          blank: 'matches every file'),
      includeFiles: _readStrings(config, 'include_files', issues,
          blank: 'matches every file'),
      customTiers: _readTiers(config, issues),
      sortExports: _readBool(config, 'sort_exports', issues) ?? false,
      removeDuplicates: _readBool(config, 'remove_duplicates', issues) ?? false,
      removeUnused: _readBool(config, 'remove_unused', issues) ?? false,
      flat: _readBool(config, 'flat', issues) ?? false,
      relativeImports: relativeImports,
      packageImports: packageImports,
      rewriteExports: _readBool(config, 'rewrite_exports', issues) ?? true,
      attachComments: _readBool(config, 'attach_comments', issues) ?? false,
      reportRoots: _readStrings(config, 'report_roots', issues,
          blank: 'matches every file'),
      ignoredDependencies: _readStrings(config, 'ignored_dependencies', issues),
      featureDepth: _readFeatureDepth(config, issues),
      // A path from the project root: `/lib/core`, written the way
      // ignored_files is, made every suggestion an absolute path.
      sharedFolder: _readSharedFolder(config, issues),
      featureNotes: _readFeatureNotes(config, issues),
      forbiddenImports: _readForbiddenImports(config, issues),
      groupProjectByFolderDepth: _readFolderDepth(config, issues),
      issues: issues,
    );
  }
}

/// [error] as one line, which ends a sentence.
///
/// `YamlException.toString()` opens with the line and column and then draws
/// the offending snippet over four more lines, which is a lot of shape for
/// something printed as a single sentence — but the position is the useful
/// half, so the first line is kept whole rather than reduced to `.message`.
String briefly(Object error) => _sentence(error is FileSystemException
    ? error.osError?.message ?? error.message
    : '$error'.split('\n').first.replaceFirst(RegExp('^Error on '), ''));

/// [text] with a `.` at the end, unless it already ends a sentence: the YAML
/// parser ends most of its messages with one, and some with a `?` (#213).
String _sentence(String text) =>
    RegExp(r'[.?!]$').hasMatch(text) ? text : '$text.';

/// Reads [key] as a [T], recording an issue instead of throwing when the value
/// is something else.
///
/// The casts these replace threw a bare `TypeError` naming only the two types
/// — `type 'String' is not a subtype of type 'bool?' in type cast` — which is
/// the one thing the user could not act on: it never said which key.
T? _readTyped<T>(
  final YamlMap config,
  final String key,
  final String expected,
  final List<String> issues,
) {
  final value = config[key];
  if (value == null) {
    // `emojis:` with nothing after it: the schema rejects the null (#155).
    if (config.containsKey(key)) {
      issues.add('option `$key` has no value. Using the default.');
    }
    return null;
  }
  if (value is T) return value;
  issues.add(
    'option `$key` expects $expected, but the value is a '
    '${value.runtimeType}. Using the default.',
  );
  return null;
}

bool? _readBool(
  final YamlMap config,
  final String key,
  final List<String> issues,
) =>
    _readTyped<bool>(config, key, 'a boolean (true or false)', issues);

int? _readInt(
  final YamlMap config,
  final String key,
  final List<String> issues,
) =>
    _readTyped<int>(config, key, 'a whole number', issues);

/// Reads `feature_depth`, which counts folders and so has to be at least 1.
int _readFeatureDepth(final YamlMap config, final List<String> issues) {
  final depth = _readInt(config, 'feature_depth', issues);
  if (depth == null) return 1;
  if (depth >= 1) return depth;
  issues.add(
    'option `feature_depth` counts folders under lib/, so it has to be 1 or '
    'more, but it is $depth. Using 1.',
  );
  return 1;
}

/// Reads `shared_folder` as a path from the root: `\` read as `/`, and `.`
/// and empty segments dropped, so `/lib/core/`, `./lib/core` and `lib\core`
/// all name `lib/core` (#289). A blank one names no folder, and is said so
/// rather than dropped (#239). One outside every `lib/` (or under a `test/`,
/// a fixture's) is said and dropped too: a file moved there could not be
/// imported from `lib/`. So is a `lib/` itself, which holds every feature.
String? _readSharedFolder(final YamlMap config, final List<String> issues) {
  final segments =
      _readTyped<String>(config, 'shared_folder', 'a folder path', issues)
          ?.replaceAll(r'\', '/')
          .split('/')
          .where((segment) => segment.isNotEmpty && segment != '.')
          .toList();
  if (segments == null) return null;
  if (segments.isEmpty) {
    issues.add(
      'option `shared_folder` names no folder, so a file several features '
      'import gets no --move. Ignoring it.',
    );
    return null;
  }
  final folder = segments.join('/');
  final lib = segments.indexOf('lib');
  if (lib < 0 ||
      segments.contains('..') ||
      segments.take(lib).contains('test')) {
    issues.add(
      'option `shared_folder` is `$folder`, which is not a folder under a '
      "package's lib/, and lib/ cannot import a file outside it. Ignoring it.",
    );
    return null;
  }
  if (segments.last == 'lib') {
    issues.add(
      'option `shared_folder` is `$folder`, which holds every feature, so '
      '--report would name no file in another feature. Ignoring it.',
    );
    return null;
  }
  return folder;
}

/// Reads `feature_notes`, a map of feature paths to one line each. A path is
/// read as `shared_folder` is, so `./lib/core/` is `lib/core`, and a note's
/// line breaks become spaces. An entry with no text is said and dropped.
Map<String, String> _readFeatureNotes(
    final YamlMap config, final List<String> issues) {
  final notes = _readTyped<YamlMap>(
      config, 'feature_notes', 'a map of feature folders to a line', issues);
  if (notes == null) return const {};
  final read = <String, String>{};
  for (final MapEntry(:key, :value) in notes.entries) {
    if (value is! String || value.trim().isEmpty) {
      issues.add(
          'option `feature_notes` gives `$key` no line of text. Ignoring it.');
      continue;
    }
    final folder = '$key'
        .replaceAll(r'\', '/')
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.')
        .join('/');
    read[folder] = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  }
  return read;
}

/// Reads `group_project_by_folder_depth`, which `--group-by-folder-depth`
/// refuses below 0. The config used to take a negative value without a word,
/// even under `--strict-config`.
int _readFolderDepth(final YamlMap config, final List<String> issues) {
  final depth = _readInt(config, 'group_project_by_folder_depth', issues);
  if (depth == null) return 0;
  if (depth >= 0) return depth;
  issues.add(
    'option `group_project_by_folder_depth` counts folders, so it has to be 0 '
    'or more, but it is $depth. Using 0.',
  );
  return 0;
}

/// Reads [key] as a list of strings, reporting both a value that is not a list
/// and an entry inside it that is not text. A bad entry costs its own line,
/// not the whole list.
///
/// With [blank], what an empty entry would do, an empty entry is skipped and
/// reported too.
List<String> _readStrings(
  final YamlMap config,
  final String key,
  final List<String> issues, {
  final String? blank,
}) {
  final value = _readTyped<YamlList>(config, key, 'a list', issues);
  if (value == null) return const [];

  final strings = <String>[];
  for (final entry in value) {
    if (entry is String && blank != null && entry.isEmpty) {
      issues.add(
        'option `$key` has a blank entry, which $blank. Skipping that entry.',
      );
      continue;
    }
    if (entry is String) {
      strings.add(entry);
      continue;
    }
    issues.add(
      'option `$key` expects a list of text, but one entry is a '
      '${entry.runtimeType}. Skipping that entry.',
    );
  }
  return strings;
}

/// Reads the `tiers` list, where each entry needs a `name` and a `pattern`.
///
/// An entry missing either used to be dropped in silence, which is the same
/// failure as the rest of this file: the tier the user wrote simply never
/// existed at runtime, and nothing said so.
List<CustomTier> _readTiers(final YamlMap config, final List<String> issues) {
  final value = _readTyped<YamlList>(
    config,
    'tiers',
    'a list of entries with `name` and `pattern`',
    issues,
  );
  if (value == null) return const [];

  final tiers = <CustomTier>[];
  for (final (index, entry) in value.indexed) {
    if (entry is! YamlMap) {
      issues.add(
        'each `tiers` entry needs `name` and `pattern`, but one entry is a '
        '${entry.runtimeType}. Skipping that entry.',
      );
      continue;
    }
    _readEntryKeys(entry, 'tiers', index, const {'name', 'pattern'}, issues);
    final name = entry['name'];
    final pattern = entry['pattern'];
    // A blank pattern is in every import line (#68), so it would take them all.
    if (name is String && pattern is String && pattern.trim().isEmpty) {
      issues.add(
        'the `tiers` entry named `$name` has a blank `pattern`, which every '
        'import contains. Skipping that entry.',
      );
      continue;
    }
    if (name is String && pattern is String) {
      tiers.add(CustomTier(name, pattern));
      continue;
    }
    issues.add(
      'each `tiers` entry needs `name` and `pattern`, both text. Skipping the '
      'entry ${name is String ? 'named `$name`' : 'at position '
          '${index + 1}'}.',
    );
  }
  return tiers;
}

/// Reads `forbidden_imports`, where each entry needs a `from` and a `to`. An
/// entry missing either is skipped with an issue, the way a tier is.
List<ForbiddenImport> _readForbiddenImports(
  final YamlMap config,
  final List<String> issues,
) {
  final value = _readTyped<YamlList>(
    config,
    'forbidden_imports',
    'a list of entries with `from` and `to`',
    issues,
  );
  if (value == null) return const [];

  final rules = <ForbiddenImport>[];
  for (final (index, entry) in value.indexed) {
    if (entry is YamlMap) {
      _readEntryKeys(
          entry, 'forbidden_imports', index, const {'from', 'to'}, issues);
    }
    final from = entry is YamlMap ? entry['from'] : null;
    final to = entry is YamlMap ? entry['to'] : null;
    if (from is String && to is String) {
      // `\1` cannot see what `from` matched: Dart reads it as an octal escape,
      // and the rule flagged imports inside the feature it meant to allow.
      // `\k<name>` is the same mistake, read as a plain `k` (#110).
      if (RegExp(r'\\(?:[1-9]|k<)').hasMatch('$from$to')) {
        issues.add(
          'a `forbidden_imports` rule cannot refer back to what `from` '
          'matched (`\\1`, `\\k<name>`): write one rule per feature. Skipping '
          'the entry at position ${index + 1}.',
        );
        continue;
      }
      // A blank regex matches every path: the rule forbade every file to
      // import, or anything to be imported, without a word (#203).
      if (from.isEmpty || to.isEmpty) {
        issues.add(
          'a `forbidden_imports` entry has a blank '
          '`${from.isEmpty ? 'from' : 'to'}`, which matches every file. '
          'Skipping the entry at position ${index + 1}.',
        );
        continue;
      }
      rules.add(ForbiddenImport(from, to));
      continue;
    }
    issues.add(
      'each `forbidden_imports` entry needs `from` and `to`, both regular '
      'expressions. Skipping the entry at position ${index + 1}.',
    );
  }
  return rules;
}

/// Reports each key of the [list] entry at [index] that is not one of
/// [known], the way an unknown top-level option is. The schema refuses them,
/// and the reader dropped them in silence, a typo (`patern`) included (#155).
void _readEntryKeys(
  final YamlMap entry,
  final String list,
  final int index,
  final Set<String> known,
  final List<String> issues,
) {
  for (final key in entry.keys) {
    final name = '$key';
    if (known.contains(name)) continue;
    final closest = _closestKey(name, known);
    issues.add(
      'unknown key `$name` in the `$list` entry at position ${index + 1}.'
      '${closest == null ? '' : ' Did you mean `$closest`?'} It is being '
      'ignored.',
    );
  }
}
