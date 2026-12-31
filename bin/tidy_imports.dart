// Dart imports:
import 'dart:convert';
import 'dart:io' hide exit, stdout;
import 'dart:io' as io show exit, stdout;
import 'dart:math';
import 'dart:typed_data';

// Package imports:
import 'package:args/args.dart';
import 'package:tint/tint.dart';
import 'package:yaml/yaml.dart';

// Project imports:
import 'package:tidy_imports/src/args.dart' as local_args;
import 'package:tidy_imports/src/config.dart';
import 'package:tidy_imports/src/config_edit.dart';
import 'package:tidy_imports/src/context.dart';
import 'package:tidy_imports/src/declarations.dart';
import 'package:tidy_imports/src/dependencies.dart';
import 'package:tidy_imports/src/diff.dart';
import 'package:tidy_imports/src/doctor.dart';
import 'package:tidy_imports/src/edit_distance.dart';
import 'package:tidy_imports/src/extract.dart';
import 'package:tidy_imports/src/files.dart' as files;
import 'package:tidy_imports/src/graph.dart';
import 'package:tidy_imports/src/graph_export.dart';
import 'package:tidy_imports/src/libraries.dart';
import 'package:tidy_imports/src/missing.dart';
import 'package:tidy_imports/src/pubspec_sort.dart' as pubspec_sort;
import 'package:tidy_imports/src/setup.dart';
import 'package:tidy_imports/src/sort.dart' as sort;
import 'package:tidy_imports/src/suggest_rules.dart';
import 'package:tidy_imports/src/version.dart' as version;

Future<void> main(List<String> args) async {
  // Every flag that mirrors a config key is negatable, so `--no-x` can switch
  // off what the config file switched on. `--no-comments` and
  // `--no-blank-lines` keep working: they are the negated forms of the
  // `comments` and `blank-lines` flags, which is exactly how they read before.
  //
  // The rest — asking for help, a version, a dry run — describe this
  // invocation rather than a preference, so there is nothing to negate.
  final parser = ArgParser()
    ..addFlag('emojis', abbr: 'e')
    ..addFlag('comments', defaultsTo: true)
    ..addFlag('blank-lines', defaultsTo: true)
    ..addFlag('sort-pubspec')
    ..addFlag('sort-exports')
    ..addFlag('remove-duplicates')
    ..addFlag('flat')
    ..addFlag('relative-imports')
    ..addFlag('package-imports')
    ..addFlag('rewrite-exports')
    ..addFlag('attach-comments')
    ..addFlag('remove-unused')
    ..addFlag('add-missing', negatable: false)
    ..addFlag('group-by-folder')
    ..addOption('group-by-folder-depth', valueHelp: 'n')
    ..addFlag('separate-relative-imports')
    ..addFlag('test-imports')
    ..addFlag('ignore-config', negatable: false)
    ..addFlag('strict-config', negatable: false)
    ..addFlag('help', abbr: 'h', negatable: false)
    ..addFlag('version', abbr: 'v', negatable: false)
    ..addFlag('exit-if-changed', negatable: false)
    ..addFlag('dry-run', negatable: false)
    ..addFlag('diff', negatable: false)
    ..addOption('stdin', valueHelp: 'path')
    ..addFlag('report', negatable: false)
    ..addFlag('short', negatable: false)
    ..addOption(
      'format',
      allowed: const [
        'text',
        'mermaid',
        'dot',
        'json',
        'sarif',
        'github',
        'paths',
      ],
      defaultsTo: 'text',
      valueHelp: 'text|mermaid|dot|json|sarif|github|paths',
    )
    ..addOption('feature-depth', valueHelp: 'n')
    ..addFlag('doctor', negatable: false)
    ..addFlag('apply', negatable: false)
    ..addFlag('move', negatable: false)
    ..addOption('moves', valueHelp: 'file')
    ..addFlag('extract', negatable: false)
    ..addFlag('deps', negatable: false)
    ..addOption('depth', valueHelp: 'n|all')
    ..addOption('context', valueHelp: 'file')
    ..addOption('budget', valueHelp: 'bytes')
    ..addOption('where', valueHelp: 'uri-or-path')
    ..addOption('from', valueHelp: 'file')
    ..addFlag('find', negatable: false)
    ..addOption('uses', valueHelp: 'name')
    ..addOption('place', valueHelp: 'file-name')
    ..addOption('feature', valueHelp: 'folder')
    ..addFlag('affected', negatable: false)
    ..addOption('since', valueHelp: 'git-ref')
    ..addFlag('why', negatable: false)
    ..addFlag('map', negatable: false)
    ..addOption('write', valueHelp: 'file')
    ..addFlag('setup-agent', negatable: false)
    ..addFlag('suggest-rules', negatable: false)
    ..addFlag('features', negatable: false)
    ..addFlag('mcp', negatable: false);

  // A typo in a flag is the same kind of mistake as a typo in a file pattern,
  // and used to be the one that printed a stack trace: `ArgParserException`
  // reached the top of main() with eight frames of `package:args` under it.
  final ArgResults argResults;
  try {
    argResults = parser.parse(args);
  } on FormatException catch (e) {
    _error(e.message);
    stderr.writeln('Run `tidy_imports --help` for the options.');
    exit(1);
  }

  if (argResults['help'] == true) {
    local_args.outputHelp();
  }

  if (argResults['version'] == true) {
    local_args.outputVersion();
  }

  // An MCP server on stdio (#142). Each tool call says what to run, so it
  // takes nothing else.
  if (argResults['mcp'] == true) {
    if (args.length > 1) {
      _error('--mcp serves the other modes as tools, so it takes no other '
          'option.');
      exit(1);
    }
    await _mcp();
    exit(0);
  }

  // The run mode is the mode flag given, the sort when there is none, and
  // _modes says what each one takes.
  final modes = [
    for (final mode in _modes)
      if (argResults.wasParsed(mode.flag)) mode,
  ];
  final mode = modes.firstOrNull ?? _sort;
  final format = argResults['format'] as String;
  final exitOnChange = argResults['exit-if-changed'] == true;
  final dryRun = argResults['dry-run'] == true;

  // Under --format=json a run answers in one document on stdout (#135), set
  // up before the first check so a refused command line answers in it too.
  // --report adds its own keys to it, and --stdin, which takes no format,
  // writes the file.
  if (format == 'json' && mode.formats.contains('json')) {
    final name = modes.isNotEmpty
        ? mode.json
        : (exitOnChange ? 'check' : (dryRun ? 'dry-run' : 'sort'));
    _json = _newDocument(
      name,
      sorting: modes.isEmpty,
      addMissing: argResults['add-missing'] == true,
    );
  }

  // One mode a run, and an option or a format the mode does not take is an
  // error, never ignored: it did nothing and said nothing (#157).
  if (modes.length > 1) {
    _error('--${modes[0].flag} and --${modes[1].flag} are separate run '
        'modes. Pass one of them.');
    exit(1);
  }
  void check(String what, bool Function(_Mode) takes) {
    if (takes(mode)) return;
    final owners = [
      for (final m in _modes)
        if (takes(m)) '--${m.flag}'
    ];
    _error(modes.isEmpty
        ? '$what only works with ${owners.join(' or ')}.'
        : '--${mode.flag} ${mode.does}, so it does not take $what.');
    exit(1);
  }

  if (argResults.rest.isNotEmpty) check('a file argument', (m) => m.files);
  for (final name in argResults.options) {
    if (argResults.wasParsed(name) &&
        name != 'format' &&
        !_modes.any((m) => m.flag == name)) {
      check('--$name', (m) => m.takes.contains(name));
    }
  }
  if (argResults.wasParsed('format')) {
    check('--format=$format', (m) => m.formats.contains(format));
  }

  // What an option needs beside it in a mode that takes it.
  final showDiff = argResults['diff'] == true;
  if (showDiff && !dryRun && !exitOnChange) {
    _error(
      '--diff shows what --dry-run or --exit-if-changed would change, '
      'so it only works with one of them.',
    );
    exit(1);
  }
  if (format == 'github' && !dryRun && !exitOnChange) {
    _error('--format=github marks the files that need sorting, so it only '
        'works with --exit-if-changed or --dry-run.');
    exit(1);
  }
  // --doctor and --suggest-rules write nothing without --apply, so a dry run
  // of one alone did nothing and said nothing.
  final doctor = argResults['doctor'] == true;
  final suggest = argResults['suggest-rules'] == true;
  if ((doctor || suggest) && dryRun && argResults['apply'] != true) {
    _error('--dry-run shows what --${mode.flag} --apply would write, so with '
        '--${mode.flag} it only works with --apply.');
    exit(1);
  }
  final report = argResults['report'] == true;
  final short = argResults['short'] == true;
  if (short && format != 'json') {
    _error('--short shortens the JSON of --report, so it only works with '
        '--format=json.');
    exit(1);
  }
  final stdinPath = argResults['stdin'] as String?;
  // A move's two paths are the positional arguments, or --moves reads the
  // pairs from a file.
  final movesFile = argResults['moves'] as String?;
  final move = argResults['move'] == true || movesFile != null;
  if (argResults['move'] == true && argResults.rest.length != 2) {
    _error(
      '--move takes two paths, the file or folder and where it goes: '
      '--move lib/a.dart lib/b.dart.',
    );
    exit(1);
  }
  final extract = argResults['extract'] == true;
  if (extract && argResults.rest.length != 2) {
    _error('--extract takes a name and the new file it goes to: --extract '
        'CartItem lib/cart_item.dart.');
    exit(1);
  }
  final deps = argResults['deps'] == true;
  if (deps && argResults.rest.isEmpty) {
    _error('--deps takes the Dart files to look at: --deps lib/main.dart.');
    exit(1);
  }
  final where = argResults['where'] as String?;
  final find = argResults['find'] == true;
  if (find && argResults.rest.isEmpty) {
    _error(_findNeedsNames);
    exit(1);
  }
  final uses = argResults['uses'] as String?;
  final place = argResults['place'] as String?;
  // --affected's files are the positional paths, or git's under --since.
  final affected = argResults['affected'] == true;
  final since = argResults['since'] as String?;
  // No ref starts with `-`, and git would read one that does as an option:
  // `--since` comes from an MCP client too (#142).
  if (since != null && since.startsWith('-')) {
    _error('--since takes a git ref, and "$since" starts with "-", which git '
        'would read as an option.');
    exit(1);
  }
  if (affected && since != null && argResults.rest.isNotEmpty) {
    _error('--since reads the changed files from git, so --affected takes '
        'no file with it.');
    exit(1);
  }
  if (affected && since == null && argResults.rest.isEmpty) {
    _error('--affected takes the changed files, --affected lib/main.dart, or '
        'reads them from git with --since=<git-ref>.');
    exit(1);
  }
  final why = argResults['why'] == true;
  if (why && argResults.rest.length != 2) {
    _error('--why takes two paths, the file and the file or folder it '
        'reaches: --why lib/a.dart lib/data/.');
    exit(1);
  }
  // A drawing has no way to show what a change added (#298).
  if (report && since != null && (format == 'mermaid' || format == 'dot')) {
    _error('--report --since prints what a change adds, so it takes '
        '--format=text, json or sarif, not --format=$format.');
    exit(1);
  }
  // --map writes a short outline of the project (#138): to stdout, or into
  // the marked block of the --write file, which --exit-if-changed checks.
  final map = argResults['map'] == true;
  final writeTo = argResults['write'] as String?;
  if (map && exitOnChange && (writeTo == null || writeTo == '-')) {
    _error('--map --exit-if-changed checks the map in a file, so it needs '
        '--write <file>.');
    exit(1);
  }
  // Unlike --map's, its block is not the only thing it would print.
  if (argResults['setup-agent'] == true && writeTo == '-') {
    _error('--setup-agent --write names the instructions file to write, so '
        'it takes no -. Without --apply, it prints what it would write.');
    exit(1);
  }

  final currentPath = Directory.current.path;

  final ({YamlMap yaml, String name}) pubspec;
  try {
    pubspec = _readPubspec(currentPath);
  } on _Refusal catch (refusal) {
    _sayRefusal(refusal);
    exit(1);
  }
  final pubspecYaml = pubspec.yaml;
  final packageName = pubspec.name;

  // --setup-agent writes the files an agent reads (#300), and reads no config.
  if (argResults['setup-agent'] == true) {
    exit(_setupAgent(
      currentPath,
      writeTo: writeTo,
      write: argResults['apply'] == true && !dryRun && !exitOnChange,
      check: exitOnChange,
    ));
  }

  // pubspec.lock may be absent in pub workspaces / monorepos where a
  // root-level lock file is used instead. Fall back to empty dependencies
  // (flutter plugin registrant skipping is disabled) rather than crashing.
  final pubspecLockFile = File('$currentPath/pubspec.lock');
  final dependencies = <dynamic>[];
  if (pubspecLockFile.existsSync()) {
    try {
      final pubspecLock = loadYaml(pubspecLockFile.readAsStringSync());
      final packages = pubspecLock is YamlMap ? pubspecLock['packages'] : null;
      if (packages is YamlMap) dependencies.addAll(packages.keys);
    } on Object {
      // Same fallback as no lock file at all: the only thing the list feeds is
      // Flutter plugin-registrant skipping, which is not worth a failed run.
    }
  }

  final strictConfig = argResults['strict-config'] == true;
  void sayIssues(List<String> issues) =>
      _sayIssues(issues, strict: strictConfig);

  final TidyConfig config;
  try {
    config = _readConfig(
      currentPath,
      pubspecYaml,
      ignore: argResults['ignore-config'] == true,
      strict: strictConfig,
    );
  } on _Refusal catch (refusal) {
    _sayRefusal(refusal);
    exit(1);
  }

  // `--doctor` judges the configuration — what every future run reads — so it
  // runs before any flag is resolved against it, and touches no Dart file.
  if (doctor) {
    exit(_doctor(
      currentPath,
      config,
      pubspecYaml,
      apply: argResults['apply'] == true,
      readOnly: exitOnChange || dryRun,
      failOnFindings: exitOnChange,
    ));
  }

  // A flag the user actually typed wins; otherwise the config decides. This
  // used to be `config.x || flag`, which meant a flag could only ever turn
  // something on — there was no way to opt out of a config key for one run.
  bool resolve(String flag, bool fromConfig) =>
      argResults.wasParsed(flag) ? argResults[flag] as bool : fromConfig;

  final sortPubspec = resolve('sort-pubspec', config.sortPubspec);
  final removeUnused = resolve('remove-unused', config.removeUnused);

  // The sort options are resolved per config: the root's here, and a
  // sub-package's own further down (#63). Every error in here is about the
  // flags alone, so the root's pass is the one that says it.
  _Sort sorterFor(TidyConfig config) {
    var relativeImports = resolve('relative-imports', config.relativeImports);
    var packageImports = resolve('package-imports', config.packageImports);

    // The two rewrite in opposite directions. A config asking for both
    // already got neither (and an issue saying so), so a clash here involves
    // a flag: one typed flag simply wins over the config for this run, two
    // are a mistake.
    if (relativeImports && packageImports) {
      final typedRelative = argResults.wasParsed('relative-imports');
      final typedPackage = argResults.wasParsed('package-imports');
      if (typedRelative && typedPackage) {
        _error(
          '--relative-imports and --package-imports rewrite in '
          'opposite directions. Pass one of them.',
        );
        exit(1);
      }
      if (typedRelative) packageImports = false;
      if (typedPackage) relativeImports = false;
    }

    final groupByFolder =
        resolve('group-by-folder', config.groupProjectByFolder);

    // A depth is a count of folder segments, so anything but a non-negative
    // integer is a user error — reported the way a bad file pattern is, not
    // as a stack trace.
    final depthArg = argResults['group-by-folder-depth'] as String?;
    var groupByFolderDepth = config.groupProjectByFolderDepth;
    if (depthArg != null) {
      final parsed = int.tryParse(depthArg);
      if (parsed == null || parsed < 0) {
        _error(
          '--group-by-folder-depth expects a non-negative integer, '
          'got "$depthArg".',
        );
        exit(1);
      }
      groupByFolderDepth = parsed;
    }

    // A configured depth turns folder grouping on all by itself, so an
    // explicit `--no-group-by-folder` has to clear it too or the flag would
    // do nothing.
    if (argResults.wasParsed('group-by-folder') && !groupByFolder) {
      groupByFolderDepth = 0;
    }

    // Everything not typed on the command line comes from the config, so an
    // option the CLI has no flag for needs nothing here.
    final options = sort.SortOptions.fromConfig(config).copyWith(
      emojis: resolve('emojis', config.emojis),
      // `comments` and `blank-lines` are stated positively on the command
      // line and negatively inside the sorter, so each crosses over here.
      noComments: !resolve('comments', !config.noComments),
      noBlankLines: !resolve('blank-lines', !config.noBlankLines),
      groupProjectByFolder: groupByFolder,
      groupProjectByFolderDepth: groupByFolderDepth,
      testImports: resolve('test-imports', config.testImports),
      separateRelativeImports:
          resolve('separate-relative-imports', config.separateRelativeImports),
      sortExports: resolve('sort-exports', config.sortExports),
      removeDuplicates: resolve('remove-duplicates', config.removeDuplicates),
      flat: resolve('flat', config.flat),
      relativeImports: relativeImports,
      packageImports: packageImports,
      rewriteExports: resolve('rewrite-exports', config.rewriteExports),
      attachComments: resolve('attach-comments', config.attachComments),
    );

    return (lines, name, libRelativePath) => sort.sortImports(lines, name,
        options: options, libRelativePath: libRelativePath);
  }

  // Under --move and --extract they are paths and a name, not patterns.
  final patterns = move || extract ? const <String>[] : argResults.rest;

  final sortFile = sorterFor(config);
  final ignoredFiles = config.ignoredFiles;

  // File patterns are regular expressions; a malformed one is a user error,
  // not a crash.
  final List<String> members;
  final Map<String, File> dartFiles;
  try {
    members = _workspaceMembers(currentPath, pubspecYaml['workspace']);
    if (report ||
        deps ||
        where != null ||
        find ||
        uses != null ||
        place != null ||
        affected ||
        why ||
        map ||
        suggest) {
      // A graph mode reads the project its own way (_importers), and threw
      // the sorter's walk away. A bad pattern still stops it here.
      files.compilePatterns(config.includeFiles, 'include_files entry');
      files.filePatterns(currentPath, report ? argResults.rest : const []);
      dartFiles = {};
    } else if (stdinPath == null) {
      dartFiles = files.dartFiles(
        currentPath,
        patterns,
        includeFiles: config.includeFiles,
        members: members,
      );
    } else {
      // The run's own file set, decided from the path: the buffer's file may
      // not be saved yet. Everything below filters it as it filters a walk.
      final relative =
          files.projectRelative(currentPath, stdinPath, mustExist: false);
      dartFiles = {
        if (relative != null &&
            files.walks(currentPath, relative,
                includeFiles: config.includeFiles, members: members))
          '$currentPath/$relative': File('$currentPath/$relative'),
      };
    }
  } on FormatException catch (e) {
    _error(e.message);
    exit(1);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    exit(1);
  }

  // Matched on the normalised relative path, the way ignored_files are: the
  // keys use the platform separator, so an exact-string check against a
  // '/'-joined path never matched on Windows and the registrant got sorted.
  final containsFlutter = dependencies.contains('flutter');
  if (containsFlutter) {
    dartFiles.removeWhere((key, _) =>
        files.toPosix(key.replaceFirst(currentPath, '')) == _registrant);
  }

  // `ignored_files` patterns are regular expressions too, and a malformed one
  // used to surface as a raw stack trace from inside removeWhere. Compile them
  // the same way positional patterns are compiled: once, up front, reported as
  // the user error they are.
  final List<RegExp> ignoreMatchers;
  try {
    ignoreMatchers = files.compilePatterns(ignoredFiles, 'ignored_files entry');
  } on FormatException catch (e) {
    _error(e.message);
    exit(1);
  }

  for (final matcher in ignoreMatchers) {
    dartFiles.removeWhere(
      (key, _) =>
          matcher.hasMatch(files.toPosix(key.replaceFirst(currentPath, ''))),
    );
  }

  // Both dry-run and exit-if-changed are read-only: they never write files.
  final readOnly = dryRun || exitOnChange;

  // Features are counted in folders, so anything but a whole number from 1
  // up is a user error, said the way a bad --group-by-folder-depth is.
  var featureDepth = config.featureDepth;
  final featureDepthArg = argResults['feature-depth'] as String?;
  if (featureDepthArg != null) {
    final parsed = int.tryParse(featureDepthArg);
    if (parsed == null || parsed < 1) {
      _error(
        '--feature-depth expects a whole number of folders, 1 or '
        'more, got "$featureDepthArg".',
      );
      exit(1);
    }
    featureDepth = parsed;
  }

  // `--report` answers questions about the project rather than tidying it, so
  // it runs on its own and writes nothing at all. It also discovers on its
  // own: the file set above is what the *sorter* touches, and using it as the
  // graph's node set deleted every edge leaving a filtered-out file.
  if (report) {
    exit(await _report(
      currentPath,
      packageName,
      pubspecYaml,
      patterns: argResults.rest,
      includeFiles: config.includeFiles,
      members: members,
      ignoreMatchers: ignoreMatchers,
      reportRoots: config.reportRoots,
      forbiddenImports: config.forbiddenImports,
      ignoredDependencies: config.ignoredDependencies,
      failOnFindings: exitOnChange,
      format: format,
      short: short,
      featureDepth: featureDepth,
      sharedFolder: config.sharedFolder,
      since: since,
    ));
  }

  if (suggest) {
    exit(_suggestRules(
      currentPath,
      packageName,
      includeFiles: config.includeFiles,
      members: members,
      existing: config.forbiddenImports,
      depth: featureDepth,
      features: argResults['features'] == true,
      apply: argResults['apply'] == true,
      readOnly: readOnly,
    ));
  }

  if (place != null) {
    exit(_place(
      currentPath,
      packageName,
      place,
      argResults['feature'] as String?,
      includeFiles: config.includeFiles,
      members: members,
      depth: featureDepth,
    ));
  }

  if (deps) {
    final depthArg = argResults['depth'] as String? ?? '1';
    final depth = int.tryParse(depthArg);
    if (depthArg != 'all' && (depth == null || depth < 1)) {
      _error('--depth expects a whole number of steps, 1 or more, or all, '
          'got "$depthArg".');
      exit(1);
    }
    exit(_deps(
      currentPath,
      packageName,
      argResults.rest,
      includeFiles: config.includeFiles,
      members: members,
      depth: depth,
      featureDepth: featureDepth,
    ));
  }

  if (argResults['context'] case final String context) {
    final budgetArg = argResults['budget'] as String?;
    final budget = budgetArg == null ? null : int.tryParse(budgetArg);
    if (budgetArg != null && (budget == null || budget < 1)) {
      _error('--budget expects a whole number of bytes, 1 or more, got '
          '"$budgetArg".');
      exit(1);
    }
    exit(_context(
      currentPath,
      packageName,
      context,
      includeFiles: config.includeFiles,
      members: members,
      featureDepth: featureDepth,
      budget: budget,
    ));
  }

  bool? importForm(TidyConfig form) => _importForm(
        resolve('relative-imports', form.relativeImports),
        resolve('package-imports', form.packageImports),
        packageTyped: argResults.wasParsed('package-imports'),
      );

  if (where != null || find) {
    final fromArg = argResults['from'] as String?;
    final package = importForm(_fromConfig(
      currentPath,
      packageName,
      config,
      fromArg,
      ignore: argResults['ignore-config'] == true,
      strict: strictConfig,
    ));
    exit(where != null
        ? _where(
            currentPath,
            packageName,
            where,
            fromArg,
            includeFiles: config.includeFiles,
            members: members,
            package: package,
          )
        : _find(
            currentPath,
            packageName,
            argResults.rest,
            fromArg,
            includeFiles: config.includeFiles,
            members: members,
            package: package,
          ));
  }

  if (uses != null) {
    exit(_uses(
      currentPath,
      packageName,
      uses,
      includeFiles: config.includeFiles,
      members: members,
      featureDepth: featureDepth,
    ));
  }

  if (affected) {
    exit(_affected(
      currentPath,
      packageName,
      argResults.rest,
      since,
      includeFiles: config.includeFiles,
      members: members,
      format: format,
    ));
  }

  if (why) {
    exit(_why(
      currentPath,
      packageName,
      argResults.rest.first,
      argResults.rest.last,
      includeFiles: config.includeFiles,
      members: members,
    ));
  }

  if (map) {
    exit(_map(
      currentPath,
      packageName,
      pubspecYaml,
      includeFiles: config.includeFiles,
      members: members,
      ignoreMatchers: ignoreMatchers,
      reportRoots: config.reportRoots,
      forbiddenImports: config.forbiddenImports,
      featureDepth: featureDepth,
      featureNotes: config.featureNotes,
      sayIssues: sayIssues,
      // - is stdout, as for --moves -: it made a file named - (#277).
      writeTo: writeTo == '-' ? null : writeTo,
      check: exitOnChange,
    ));
  }

  // A sub-package with a config of its own is sorted by it, as a run inside
  // that package (the way melos runs it) sorts it: under the root's options
  // the two runs undid each other (#63). Read before anything is written, so
  // --strict-config can still refuse.
  final packageNames = <String, String?>{};
  final sorters = <String, _Sort>{};
  final ownIgnored = <String, List<RegExp>>{};
  final ownSortPubspec = <String, bool>{};
  // The package roots the run's files belong to, the root's first: the only
  // ones whose config is read and whose pubspec --sort-pubspec sorts (#74). A
  // narrowed run read and sorted every package's (#84).
  final seen = <String>{currentPath};
  // Its include_files are matched from its root too, as a run inside it
  // matches them, on what the run's patterns and the root's ignored_files
  // leave (#324). shortcut: a regex pattern gets them only from a package the
  // narrowed walk reached; seed it from the whole walk, as named files are, if
  // someone narrows a run that way.
  final narrow = files.filePatterns(currentPath, patterns);
  final included = <String, File>{};
  // A file they bring in may sit in a package below, whose config counts too.
  final reached = dartFiles.keys.toList();
  // A file named on the command line or through --stdin that the walk left
  // out may be one a package's include_files take. Each package it sits in is
  // read when a root run reads it: when a walk, the whole one or a package's
  // include_files, reaches a file of its (#326).
  final named = [
    for (final arg in stdinPath != null ? [stdinPath] : patterns)
      if (files.projectRelative(currentPath, arg, mustExist: stdinPath == null)
          case final relative?)
        '$currentPath/$relative',
  ];
  // Whether the package [path] belongs to holds a named file.
  bool holdsNamed(String path) {
    final root = files.toPosix(
        _owningPackage(currentPath, path, packageName, packageNames).root);
    return named.any((file) => files.toPosix(file).startsWith('$root/'));
  }

  final taken = dartFiles.keys.map(files.toPosix).toSet();
  if (argResults['ignore-config'] != true &&
      named.any((path) => !taken.contains(files.toPosix(path)))) {
    try {
      for (final path in files
          .dartFiles(currentPath, const [],
              includeFiles: config.includeFiles, members: members)
          .keys) {
        final relative = files.toPosix(path.replaceFirst(currentPath, ''));
        if (holdsNamed(path) &&
            !ignoreMatchers.any((m) => m.hasMatch(relative))) {
          reached.add(path);
        }
      }
    } on FileSystemException catch (e) {
      _error(_unlistable(currentPath, e));
      exit(1);
    }
  }
  for (var i = 0; i < reached.length; i++) {
    final filePath = reached[i];
    final root =
        _owningPackage(currentPath, filePath, packageName, packageNames).root;
    if (!seen.add(root) || argResults['ignore-config'] == true) continue;
    final own = _ownConfig(root);
    if (own == null) continue;
    final where =
        files.toPosix(root.replaceFirst(currentPath, '')).substring(1);
    sayIssues([for (final issue in own.issues) '$where: $issue']);
    try {
      ownIgnored[root] =
          files.compilePatterns(own.ignoredFiles, 'ignored_files entry');
    } on FormatException catch (e) {
      _error('$where: ${e.message}');
      exit(1);
    }
    sorters[root] = sorterFor(own);
    ownSortPubspec[root] = resolve('sort-pubspec', own.sortPubspec);
    if (own.includeFiles.isEmpty) continue;
    final under = '${files.toPosix(root)}/';
    try {
      files
          .dartFiles(root, const [], includeFiles: own.includeFiles)
          .forEach((path, file) {
        final relative = files.toPosix(path.replaceFirst(currentPath, ''));
        if (ignoreMatchers.any((m) => m.hasMatch(relative))) return;
        if (stdinPath == null &&
            (narrow.isEmpty || narrow.any((m) => m.hasMatch(relative)))) {
          if (!dartFiles.containsKey(path)) reached.add(path);
          included[path] = file;
        } else if (holdsNamed(path)) {
          // Not in the run, but its package, nested here, is read for the
          // named file, as the root run reads it.
          reached.add(path);
        }
      });
      // An editor's buffer may not be saved yet: --stdin decides from the
      // path, as it does for the root's include_files.
      for (final path in stdinPath == null ? const <String>[] : named) {
        if (files.toPosix(path).startsWith(under) &&
            files.walks(root, files.toPosix(path).substring(under.length),
                includeFiles: own.includeFiles) &&
            !ignoreMatchers.any((m) => m
                .hasMatch(files.toPosix(path.replaceFirst(currentPath, ''))))) {
          if (!dartFiles.containsKey(path)) reached.add(path);
          included[path] = File(path);
        }
      }
    } on FormatException catch (e) {
      _error('$where: ${e.message}');
      exit(1);
    } on FileSystemException catch (e) {
      _error(_unlistable(currentPath, e));
      exit(1);
    }
  }
  dartFiles.addAll(included);
  // A package read only for a named file the run left out keeps its pubspec.
  seen.retainAll({
    currentPath,
    for (final path in dartFiles.keys)
      _owningPackage(currentPath, path, packageName, packageNames).root,
  });
  // Read from the sub-package's root, as a run inside it reads them; the
  // root's ignored_files have already applied to every file.
  dartFiles.removeWhere((filePath, _) {
    final root =
        _owningPackage(currentPath, filePath, packageName, packageNames).root;
    final relative = files.toPosix(filePath.replaceFirst(root, ''));
    return ownIgnored[root]?.any((m) => m.hasMatch(relative)) ?? false;
  });

  // Each package root's gen-l10n output, read once (#323).
  final l10nFiles = <String, String?>{};
  // One file's content as the run leaves it: null for a generated file — the
  // generator orders its own output and `build_runner` writes it back (#71) —
  // else the sort's result and the text to write when it changed. The sort
  // loop and --stdin share it, so an editor gets what a run would write. The
  // import lines [imports] go in first, for the sort to file (#297).
  ({sort.ImportSortData result, String output})? sortContent(
    String filePath,
    String rawContent, {
    List<String> imports = const [],
  }) {
    // Keep the file's line ending (CRLF on Windows): rewriting it to LF made
    // a whole-file diff. The first line break decides, as it does for
    // `dart format`: one stray CRLF line used to turn an LF file into CRLF
    // (#52).
    final firstBreak = rawContent.indexOf('\n');
    final usesCrlf = firstBreak > 0 && rawContent[firstBreak - 1] == '\r';
    // Split on \n alone: LineSplitter also breaks on a lone \r, and the join
    // turned one inside a string literal into \n (#149). The \r of a \r\n
    // still goes, so a stray CRLF line takes the first line's ending (#52).
    final lines = [
      for (final line in rawContent.split('\n'))
        line.endsWith('\r') ? line.substring(0, line.length - 1) : line,
    ];
    if (lines.last.isEmpty) lines.removeLast();
    final owner =
        _owningPackage(currentPath, filePath, packageName, packageNames);
    if (sort.isGenerated(lines) ||
        _fromGenL10n(owner.root, filePath, l10nFiles)) {
      return null;
    }

    final sortWith = sorters[owner.root] ?? sortFile;
    final result = sortWith(
      imports.isEmpty ? lines : sort.addImports(lines, imports),
      owner.name,
      _libRelativePath(owner.root, filePath),
    );
    final sorted = result.sortedFile;
    return (
      result: result,
      output: usesCrlf ? sorted.replaceAll('\n', '\r\n') : sorted,
    );
  }

  // The buffer goes out as the run would write its file, and stdout carries
  // nothing else: warnings went to stderr above. A path the run leaves alone
  // (not walked, ignored, generated) or a buffer already sorted is echoed byte
  // for byte. Nothing is written to disk, and --remove-unused and
  // --sort-pubspec from the config are skipped with the rest of the run.
  if (stdinPath != null) {
    final input = await stdin.expand((chunk) => chunk).toList();
    List<int> output = input;
    final filePath = dartFiles.keys.firstOrNull;
    if (filePath != null) {
      final String rawContent;
      try {
        // Drops a byte order mark, as readAsStringSync does.
        rawContent = utf8.decode(input);
      } on FormatException catch (e) {
        // What the sort loop does with a file it cannot read: it stays as it
        // is, and the run fails.
        _error('could not read $stdinPath: ${e.message}');
        io.stdout.add(input);
        exit(1);
      }
      final sorted = sortContent(filePath, rawContent);
      if (sorted?.result.unterminatedAt case final line?) {
        _error('$stdinPath: ${_unterminated(line)}');
        io.stdout.add(input);
        exit(1);
      }
      if (sorted != null && sorted.result.updated) {
        // The mark goes back, as files.rewrite puts it back (#54).
        output = utf8.encode('${files.byteOrderMark(input)}${sorted.output}');
      }
    }
    io.stdout.add(output);
    exit(0);
  }

  // Before --remove-unused and --sort-pubspec from the config: a move sorts
  // the files it touched and nothing else.
  if (move) {
    exit(_move(
      currentPath,
      packageName,
      pairs: movesFile == null
          ? [(argResults.rest.first, argResults.rest.last)]
          : _readMoves(movesFile),
      includeFiles: config.includeFiles,
      members: members,
      runFiles: dartFiles,
      ignoreMatchers: ignoreMatchers,
      forbiddenImports: config.forbiddenImports,
      sortContent: sortContent,
      dryRun: dryRun,
      showDiff: showDiff,
    ));
  }

  if (extract) {
    exit(_extract(
      currentPath,
      packageName,
      argResults.rest.first,
      argResults.rest.last,
      includeFiles: config.includeFiles,
      members: members,
      runFiles: dartFiles,
      ignoreMatchers: ignoreMatchers,
      forbiddenImports: config.forbiddenImports,
      featureDepth: featureDepth,
      package: importForm(config),
      sortContent: sortContent,
      dryRun: dryRun,
      showDiff: showDiff,
    ));
  }

  // A pattern with a typo, or an ignored_files entry that takes everything,
  // used to pass the gate having checked nothing (#64); --report already
  // refused that. Files named one by one, as a pre-commit hook hands them over,
  // that the run leaves out are an answer, not a typo (#91).
  final onlyFiles = argResults.rest.isNotEmpty &&
      argResults.rest
          .every((arg) => files.projectRelative(currentPath, arg) != null);
  if (exitOnChange && dartFiles.isEmpty && !onlyFiles) {
    _error(
        '--exit-if-changed with no Dart file to check. Check the patterns and '
        'ignored_files, and run from the project root.',
        label: '🚨 ');
    exit(1);
  }

  // `dart analyze` says which names are undefined, and --find's reader which
  // project file declares each (#297). Before `dart fix`, which only removes
  // imports; the sort loop puts the lines in and files them.
  final missing = argResults['add-missing'] == true
      ? _missingImports(
          currentPath,
          packageName,
          dartFiles,
          narrowed: argResults.rest.isNotEmpty,
          includeFiles: config.includeFiles,
          members: members,
          package: importForm(config),
        )
      : const <String, List<String>>{};
  if (missing == null) exit(1);

  // Whether an import is *used* is a question about resolved elements, not
  // about text, and this tool deliberately never resolves anything. The
  // analyzer already answers it — and ships with every SDK — so `dart fix`
  // does the removal and the sort that follows tidies up the gaps it leaves.
  // It runs before the sort header is opened, so their output never shares a
  // line.
  var unusedFound = false;
  if (removeUnused) {
    // `dart fix` takes a single directory, so it always covers the whole
    // project. Saying so beats quietly editing a file the patterns or
    // `ignored_files` were meant to keep out of the run.
    if (argResults.rest.isNotEmpty || ignoredFiles.isNotEmpty) {
      _warn('--remove-unused runs `dart fix` over the whole '
          'project; file patterns and ignored_files do not narrow it.');
    }
    // shortcut: a file `dart fix` edits and the sort then leaves alone is not
    // in the JSON `changed`; read the paths from `dart fix`'s output if a
    // caller needs them.
    final unused = _removeUnusedImports(currentPath, readOnly: readOnly);
    if (unused.exitCode != 0) exit(unused.exitCode);
    unusedFound = unused.proposed;
  }

  final label = readOnly ? 'Checking' : 'Sorting';
  stdout.write('┏━━ $label ${_plural(dartFiles.length, 'dart file')}');
  if (dryRun) stdout.write(' (dry run — no files will be written)');

  final stopwatch = Stopwatch()..start();
  final sortedFiles = <String>[];
  var duplicatesRemoved = 0;
  var failed = 0;
  // Read, but left as they are: they do not parse (#257).
  var unterminated = 0;
  var checked = 0;
  var unchanged = 0;
  var generated = 0;
  final success = '✔'.green();
  // Printed after the summary, so the tree above stays in one piece.
  final diffs = StringBuffer();

  for (final filePath in dartFiles.keys) {
    final file = dartFiles[filePath];
    if (file == null) continue;
    final path = files.toPosix(filePath.replaceFirst(currentPath, ''));

    final String rawContent;
    try {
      rawContent = file.readAsStringSync();
    } on FileSystemException catch (e) {
      // A Latin-1 file, or one we may not read. Skipping it is safe here —
      // it simply stays unsorted — but it is still an error, reported once.
      // The header line above is still open; close it before the first error.
      _error(
        'could not read $path: ${e.osError?.message ?? e.message}',
        label: failed + unterminated == 0 ? '\nError: ' : 'Error: ',
      );
      failed++;
      continue;
    }
    final adding = missing[filePath] ?? const [];
    final sorted = sortContent(filePath, rawContent, imports: adding);
    if (sorted == null) {
      generated++;
      _add('skipped', {'path': path.substring(1), 'reason': 'generated'});
      continue;
    }
    if (sorted.result.unterminatedAt case final line?) {
      _error(
        '$path: ${_unterminated(line)}',
        label: failed + unterminated == 0 ? '\nError: ' : 'Error: ',
      );
      unterminated++;
      continue;
    }
    checked++;
    duplicatesRemoved += sorted.result.duplicatesRemoved;
    // Read with the added imports, a file the sort leaves alone has changed.
    if (!sorted.result.updated && adding.isEmpty) {
      unchanged++;
      continue;
    }

    String? diff;
    if (showDiff) {
      // `rewrite` keeps the byte order mark, so the file has it on both sides
      // and a diff without it does not apply (#102).
      final mark = files.byteOrderMark(file.readAsBytesSync());
      diff = unifiedDiff(
          '$mark$rawContent', '$mark${sorted.output}', path.substring(1));
      diffs.write(diff);
    }
    if (!readOnly) {
      // A read-only file used to end the whole run in a stack trace, leaving
      // every file after it unsorted. It is one error line now, like a file
      // that could not be read, and the run goes on.
      try {
        files.rewrite(file, sorted.output);
      } on FileSystemException catch (e) {
        _error(
          'could not write $path: ${e.osError?.message ?? e.message}',
          label: failed + unterminated == 0 ? '\nError: ' : 'Error: ',
        );
        failed++;
        continue;
      }
    }
    sortedFiles.add(filePath);
    _add('changed', {
      'path': path.substring(1),
      if (diff != null) 'diff': diff,
    });
  }
  _json?['unchanged'] = unchanged;

  stopwatch.stop();

  if (sortedFiles.length > 1) stdout.write('\n');

  final verb = exitOnChange
      ? 'Needs sorting:'
      : (dryRun ? 'Would sort' : 'Sorted imports for');
  for (var i = 0; i < sortedFiles.length; i++) {
    final file = dartFiles[sortedFiles[i]]!;
    final relativePath = files.toPosix(file.path.replaceFirst(currentPath, ''));
    final isLast = i == sortedFiles.length - 1;
    stdout.writeln(
      '${sortedFiles.length == 1 ? '\n' : ''}┃  ${isLast ? '┗' : '┣'}━━ $success $verb $relativePath',
    );
  }

  if (sortedFiles.isEmpty) stdout.write('\n');

  final elapsed = (stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(2);
  // Under --exit-if-changed the count is of files *checked*: it used to print
  // the unsorted ones under that word, so a clean run said "Checked 0 files".
  // Generated files are left out: the loop never looks at them (#82).
  final summary = exitOnChange
      ? 'Checked ${_plural(checked, 'file')}, ${sortedFiles.length} need sorting'
      : '${dryRun ? 'Would sort' : 'Sorted'} ${_plural(sortedFiles.length, 'file')}';
  final folded = duplicatesRemoved == 0
      ? ''
      : ', ${dryRun || exitOnChange ? 'found' : 'dropped'} $duplicatesRemoved '
          'duplicate ${duplicatesRemoved == 1 ? 'import' : 'imports'}';
  // The header above counted them; say where the difference went (#82).
  final leftAlone = generated == 0 ? '' : ', $generated generated left alone';
  stdout.writeln('┗━━ $success $summary$folded$leftAlone in ${elapsed}s');
  // One workflow command per file, so GitHub marks it in the pull request. The
  // path is absolute: the runner makes it relative to the checkout, so a
  // package in a subfolder is marked where it is.
  final github = format == 'github';
  if (github) {
    for (final path in sortedFiles) {
      stdout.writeln(githubError(
          path, 'Imports are not sorted. Run dart run tidy_imports.'));
    }
  }

  // Optionally sort pubspec.yaml dependency sections (issue import_sorter#89):
  // the root's, and each covered sub-package's under its own config when it
  // has one, so a root run and a run inside the package agree (#74).
  var pubspecsUnsorted = 0;
  // A sort refused because it would change what the pubspec says: the file
  // was read fine, so it is not one that "could not be read or written".
  var refused = 0;
  for (final pubspecFile in [
    for (final root in seen)
      if (ownSortPubspec[root] ?? sortPubspec) File('$root/pubspec.yaml'),
  ]) {
    final name = files
        .toPosix(pubspecFile.path.replaceFirst(currentPath, ''))
        .substring(1);
    final original = pubspecFile.readAsStringSync();
    final sorted = pubspec_sort.sortPubspec(
      original,
      onUnsortable: (section) => _warn(
        '$name: an alias in `$section` would sort above its '
        'anchor, and the file would no longer load. That section was left in '
        'its order.',
      ),
    );
    if (sorted != original && !_samePubspec(original, sorted)) {
      // The sort moves lines, so a layout it misreads moves a value from one
      // dependency to another. It did, once, and wrote a pubspec that no
      // longer parsed. The result is read back first now: a sort that would
      // change what the file says is refused, never written.
      _error('$name is laid out in a way --sort-pubspec '
          'cannot reorder without changing what it says. It was left as it '
          'is — please open an issue with the dependency section.');
      refused++;
    } else if (sorted != original) {
      pubspecsUnsorted++;
      String? diff;
      if (showDiff) {
        final mark = files.byteOrderMark(pubspecFile.readAsBytesSync());
        diff = unifiedDiff('$mark$original', '$mark$sorted', name);
        diffs.write(diff);
      }
      var written = true;
      if (!readOnly) {
        try {
          files.rewrite(pubspecFile, sorted);
        } on FileSystemException catch (e) {
          _error('could not write $name: '
              '${e.osError?.message ?? e.message}');
          failed++;
          written = false;
        }
      }
      final pubspecVerb =
          exitOnChange ? 'Needs sorting:' : (dryRun ? 'Would sort' : 'Sorted');
      if (written) {
        stdout.writeln('$success $pubspecVerb $name dependencies');
        _add('changed', {'path': name, if (diff != null) 'diff': diff});
        if (github) {
          stdout.writeln(githubError(pubspecFile.path,
              'Dependencies are not sorted. Run dart run tidy_imports.'));
        }
      }
    }
  }

  stdout.write(diffs);

  if (unterminated > 0) {
    stderr.writeln(
        '\n🚨 $unterminated file(s) have a directive that never ends.');
  }
  if (failed > 0) {
    stderr.writeln('\n🚨 $failed file(s) could not be read or written.');
  }
  if (failed > 0 || unterminated > 0 || refused > 0) exit(1);

  // In CI mode, fail after reporting everything that needs attention.
  if (exitOnChange && (sortedFiles.isNotEmpty || pubspecsUnsorted > 0)) {
    final count = sortedFiles.length + pubspecsUnsorted;
    stderr.writeln(
      '\n🚨 $count file(s) are not sorted. Run `dart run tidy_imports` to fix.',
    );
  }
  // `dart fix --dry-run` exits 0 whether or not it found anything, so the
  // unused imports it lists have to be counted here or the gate passes on
  // a project the next real run would change.
  if (exitOnChange && unusedFound) {
    _error(
        'Unused imports found. Run `dart run tidy_imports --remove-unused` to '
        'remove them.',
        label: '\n🚨 ');
  }
  if (exitOnChange &&
      (sortedFiles.isNotEmpty || pubspecsUnsorted > 0 || unusedFound)) {
    exit(1);
  }
  exit(0);
}

/// A run mode: the flag that picks it, what it [does] for the sentence that
/// refuses what it does not take, its JSON `mode`, whether it takes
/// positional arguments, and the formats and options it takes. main() checks
/// the modes and options of every command line against this table alone.
typedef _Mode = ({
  String flag,
  String does,
  String json,
  bool files,
  Set<String> formats,
  Set<String> takes,
});

/// The options that shape the sort of a file, which every mode that sorts one
/// takes. --sort-pubspec and --remove-unused cover the whole project, so only
/// the sort itself takes them.
const _sortOptions = {
  'emojis',
  'comments',
  'blank-lines',
  'sort-exports',
  'remove-duplicates',
  'flat',
  'relative-imports',
  'package-imports',
  'rewrite-exports',
  'attach-comments',
  'group-by-folder',
  'group-by-folder-depth',
  'separate-relative-imports',
  'test-imports',
};

const _configOptions = {'ignore-config', 'strict-config'};

/// The modes a flag picks, in the order the JSON `mode` of a refused command
/// line with two of them follows.
const _modes = <_Mode>[
  (
    flag: 'stdin',
    does: 'sorts one file from stdin to stdout',
    json: 'stdin',
    files: false,
    formats: {},
    takes: {..._sortOptions, ..._configOptions, 'dry-run'},
  ),
  (
    flag: 'doctor',
    does: 'judges the configuration',
    json: 'doctor',
    files: false,
    formats: {'text', 'json'},
    takes: {'strict-config', 'exit-if-changed', 'dry-run', 'apply'},
  ),
  (
    flag: 'report',
    does: 'reads the import graph',
    json: 'report',
    files: true,
    formats: {'text', 'mermaid', 'dot', 'json', 'sarif'},
    takes: {
      ..._configOptions,
      'exit-if-changed',
      'feature-depth',
      'since',
      'short',
    },
  ),
  (
    flag: 'move',
    does: 'moves files and rewrites what points at them',
    json: 'move',
    files: true,
    formats: {'text', 'json'},
    takes: {..._sortOptions, ..._configOptions, 'dry-run', 'diff'},
  ),
  (
    flag: 'moves',
    does: 'moves files and rewrites what points at them',
    json: 'move',
    files: false,
    formats: {'text', 'json'},
    takes: {..._sortOptions, ..._configOptions, 'dry-run', 'diff'},
  ),
  (
    flag: 'extract',
    does: 'moves one declaration to a file of its own',
    json: 'extract',
    files: true,
    formats: {'text', 'json'},
    takes: {..._sortOptions, ..._configOptions, 'dry-run', 'diff'},
  ),
  (
    flag: 'deps',
    does: 'lists what a file imports and what imports it',
    json: 'deps',
    files: true,
    formats: {'text', 'json'},
    takes: {..._configOptions, 'depth'},
  ),
  (
    flag: 'context',
    does: 'lists what to read before editing one file',
    json: 'context',
    files: false,
    formats: {'text', 'json'},
    takes: {..._configOptions, 'budget', 'feature-depth'},
  ),
  (
    flag: 'where',
    does: 'looks up one URI or path',
    json: 'where',
    files: false,
    formats: {'text', 'json'},
    // The two that choose the form of the directive it writes.
    takes: {..._configOptions, 'relative-imports', 'package-imports', 'from'},
  ),
  (
    flag: 'find',
    does: 'looks up where names are declared',
    json: 'find',
    files: true,
    formats: {'text', 'json'},
    takes: {..._configOptions, 'relative-imports', 'package-imports', 'from'},
  ),
  (
    flag: 'uses',
    does: 'lists the files that use a name',
    json: 'uses',
    files: false,
    formats: {'text', 'json'},
    takes: _configOptions,
  ),
  (
    flag: 'place',
    does: 'suggests the folder for a new file',
    json: 'place',
    files: false,
    formats: {'text', 'json'},
    takes: {..._configOptions, 'feature-depth', 'feature'},
  ),
  (
    flag: 'affected',
    does: 'lists the tests a change reaches',
    json: 'affected',
    files: true,
    formats: {'text', 'json', 'paths'},
    takes: {..._configOptions, 'since'},
  ),
  (
    flag: 'why',
    does: 'finds the chain of imports between two files',
    json: 'why',
    files: true,
    formats: {'text', 'json'},
    takes: _configOptions,
  ),
  (
    flag: 'map',
    does: 'writes an outline of the project',
    json: 'map',
    files: false,
    formats: {'text', 'json'},
    takes: {..._configOptions, 'exit-if-changed', 'feature-depth', 'write'},
  ),
  (
    flag: 'setup-agent',
    does: 'sets up an AI agent',
    json: 'setup-agent',
    files: false,
    formats: {'text', 'json'},
    takes: {'apply', 'dry-run', 'exit-if-changed', 'write'},
  ),
  (
    flag: 'suggest-rules',
    does: 'suggests forbidden_imports rules',
    json: 'suggest-rules',
    files: false,
    formats: {'text', 'json'},
    takes: {
      ..._configOptions,
      'feature-depth',
      'features',
      'apply',
      'dry-run',
    },
  ),
];

/// The sort, the mode of a run with no mode flag. Its JSON `mode` is `check`
/// under --exit-if-changed and `dry-run` under --dry-run.
const _Mode _sort = (
  flag: '',
  does: 'sorts the imports',
  json: 'sort',
  files: true,
  formats: {'text', 'json', 'github'},
  takes: {
    ..._sortOptions,
    ..._configOptions,
    'sort-pubspec',
    'remove-unused',
    'add-missing',
    'exit-if-changed',
    'dry-run',
    'diff',
  },
);

/// A reason a run cannot go on, which whoever runs it says its own way:
/// [main] says it and exits, [_findInProcess] puts it in its document (#313).
/// The [hint] is a second line.
class _Refusal implements Exception {
  _Refusal(this.message, [this.hint]);

  final String message;
  final String? hint;
}

/// Says [refusal] as every run does: the error, then the line that helps.
void _sayRefusal(_Refusal refusal) {
  _error(refusal.message);
  if (refusal.hint case final hint?) stderr.writeln(hint);
}

/// What `--find` takes, said when it has none.
const _findNeedsNames = '--find takes the names to look up: --find '
    'UserRepository.';

/// The pubspec in [currentPath] and the name it declares, or the [_Refusal]
/// that says why there is none.
///
/// The package name is what tells your own imports from everyone else's, so
/// there is no useful run without it. It used to fail as
/// `type 'Null' is not a subtype of type 'String' in type cast`.
({YamlMap yaml, String name}) _readPubspec(String currentPath) {
  final file = File('$currentPath/pubspec.yaml');
  if (!file.existsSync()) {
    throw _Refusal(
      'pubspec.yaml not found in $currentPath',
      'Run tidy_imports from the root of your Dart project.',
    );
  }
  final dynamic parsed;
  try {
    parsed = loadYaml(file.readAsStringSync());
  } on Object catch (e) {
    // A YamlException draws the offending snippet over four more lines; the
    // first one carries the position, which is the half worth printing.
    throw _Refusal('pubspec.yaml could not be read: ${'$e'.split('\n').first}');
  }
  if (parsed is! YamlMap) throw _Refusal('pubspec.yaml is not a map of keys.');
  final name = parsed['name'];
  if (name is! String || name.isEmpty) {
    throw _Refusal(
      'pubspec.yaml declares no `name:`.',
      'tidy_imports needs it to tell the imports of your own package from '
          'the ones that come from pub.',
    );
  }
  return (yaml: parsed, name: name);
}

/// Configuration problems are said out loud, and this is the only place that
/// says them — `lib/` collects them as data and prints nothing.
///
/// They used to be invisible. A file in the pubspec shape, or a key with a
/// typo in it, was read, understood as nothing, and replaced by defaults: the
/// run reported success while doing the opposite of what the file asked for,
/// and there was no output anywhere to suggest otherwise. So a warning is the
/// default, not an opt-in — a diagnostic nobody turns on would leave the
/// silence exactly where it was.
///
/// `--strict-config` ([strict]) is for CI, where "it warned" and "nobody read
/// it" are the same thing. It exits before the first file is touched: a
/// refusal that had already rewritten the project would be a strange kind of
/// refusal. Only [main] passes it: [_findInProcess] must not exit.
void _sayIssues(List<String> issues, {required bool strict}) {
  if (issues.isEmpty) return;
  for (final issue in issues) {
    (strict ? _error : _warn)(issue);
  }
  if (strict) {
    stderr.writeln(
      'Refusing to run under --strict-config. Fix the configuration, or '
      'drop the flag to continue with the defaults it fell back to.',
    );
    exit(1);
  }
}

/// The configuration of the project in [currentPath], its problems said, with
/// the patterns it holds compiled here as well as in [_report], so a malformed
/// one stops every mode before anything is written, not only --report (#153).
/// [ignore] reads none (`--ignore-config`).
TidyConfig _readConfig(
  String currentPath,
  YamlMap pubspec, {
  bool ignore = false,
  bool strict = false,
}) {
  final config = ignore
      ? TidyConfig.fromYaml(null)
      : TidyConfig.load(currentPath, pubspec);
  _sayIssues(config.issues, strict: strict);
  try {
    files.compilePatterns(config.reportRoots, 'report_roots entry');
    for (final rule in config.forbiddenImports) {
      rule.compile();
    }
  } on FormatException catch (e) {
    throw _Refusal(e.message);
  }
  return config;
}

/// The config a directive in the file [fromArg] gets its form from: the one of
/// the package the file is in, as the sort reads it for that file (#63), the
/// root's [config] for a file of the root and when there is no file. The root's
/// gave a line the next run rewrote (#232). Its problems are said as a sort
/// says them, so --strict-config refuses (#269).
TidyConfig _fromConfig(
  String currentPath,
  String packageName,
  TidyConfig config,
  String? fromArg, {
  bool ignore = false,
  bool strict = false,
}) {
  final fromPath = fromArg == null
      ? null
      : files.projectRelative(currentPath, fromArg, mustExist: false);
  final fromRoot = fromPath == null || ignore
      ? currentPath
      : _owningPackage(currentPath, '$currentPath/$fromPath', packageName, {})
          .root;
  final own = fromRoot == currentPath ? null : _ownConfig(fromRoot);
  if (own == null) return config;
  final dir =
      files.toPosix(fromRoot.replaceFirst(currentPath, '')).substring(1);
  _sayIssues([for (final issue in own.issues) '$dir: $issue'], strict: strict);
  return own;
}

/// The form of a directive tidy_imports writes: the typed flag, else the
/// config's, else (null) what the project already writes. A config with both
/// gets neither, and two typed flags have been refused by now, so both on
/// means one was typed: [packageTyped] says it was `--package-imports`.
bool? _importForm(
  bool relativeImports,
  bool packageImports, {
  bool packageTyped = false,
}) =>
    relativeImports && packageImports
        ? packageTyped
        : packageImports
            ? true
            : (relativeImports ? false : null);

/// The document `--format=json` starts as for the mode [name] (#135): its
/// keys, with nothing in them yet. [sorting] is a run with no mode, which
/// adds the keys of the sort, and [addMissing] those of `--add-missing`.
Map<String, Object?> _newDocument(
  String name, {
  bool sorting = false,
  bool addMissing = false,
}) =>
    {
      // One version with --report's, whose keys go into this document.
      'schemaVersion': reportSchemaVersion,
      'tool': version.packageName,
      'version': version.packageVersion,
      'mode': name,
      'ok': true,
      if (name == 'doctor') 'mismatches': [],
      if (name == 'move') 'moved': [],
      if (name == 'deps') 'deps': [],
      if (name == 'context') 'context': null,
      if (name == 'where') 'where': null,
      if (name == 'find') 'find': [],
      if (name == 'uses' || name == 'extract') ...{
        name: null,
        'ambiguous': false,
        'candidates': [],
      },
      if (name == 'place') 'place': null,
      if (name == 'affected') 'affected': [],
      if (name == 'why') 'why': null,
      if (name == 'map') 'map': null,
      if (name == 'map') 'features': [],
      if (name == 'suggest-rules') 'rules': [],
      'changed': [],
      if (sorting) ...{
        'unchanged': 0,
        'skipped': [],
        if (addMissing) ...{
          'added': [],
          'notAdded': [],
        },
      },
      'warnings': [],
      'errors': [],
    };

/// The document `--format=json` writes for this run, or null when it writes
/// none (#135).
Map<String, Object?>? _json;

/// Where the text for a person goes: stdout, or nowhere under
/// `--format=json`, whose document is the whole of stdout. It hides dart:io's,
/// so no line written in this file can land next to the document.
StringSink get stdout => _json == null ? io.stdout : StringBuffer();

/// Ends the run with [code]. Under `--format=json` the document goes to stdout
/// first, `ok` when [code] is 0; it hides dart:io's, so every way out writes
/// it.
Never exit(int code) {
  final json = _json;
  if (json != null) {
    json['ok'] = code == 0;
    io.stdout.writeln(const JsonEncoder.withIndent('  ').convert(json));
  }
  io.exit(code);
}

/// Says [message] on stderr after [label], as every run does, and puts it in
/// the document's `errors`.
void _error(String message, {String label = 'Error: '}) {
  stderr.writeln('$label$message');
  _add('errors', message);
}

/// Says [message] on stderr as a warning, and puts it in the document's
/// `warnings`.
void _warn(String message) {
  stderr.writeln('Warning: $message');
  _add('warnings', message);
}

/// Adds [entry] to the document's list under [key], when there is a document.
void _add(String key, Object entry) => (_json?[key] as List?)?.add(entry);

/// Puts the keys of `--report`'s [document] into the run's (#135), before
/// `warnings` and `errors`, which stay last as in every other mode. Both have
/// the one [reportSchemaVersion], which keeps its place.
void _putReport(Map<String, Object?> document) {
  final json = _json!;
  final last = {
    'warnings': json.remove('warnings'),
    'errors': json.remove('errors'),
  };
  json
    ..addAll(document)
    ..addAll(last);
}

/// Whether [before] and [after] read as the same YAML document, mapping key
/// order aside — all `--sort-pubspec` is allowed to change.
bool _samePubspec(String before, String after) {
  Object? canonical(Object? node) {
    if (node is Map) {
      final entries = [
        for (final entry in node.entries)
          MapEntry('${entry.key}', canonical(entry.value)),
      ]..sort((a, b) => a.key.compareTo(b.key));
      return Map.fromEntries(entries);
    }
    if (node is List) return [for (final item in node) canonical(item)];
    return node;
  }

  // A YAML .inf or .nan has no JSON form, and threw past the catch (#150);
  // its text compares just as well.
  String encode(String yaml) =>
      jsonEncode(canonical(loadYaml(yaml)), toEncodable: (value) => '$value');

  try {
    return encode(before) == encode(after);
  } on YamlException {
    return false;
  }
}

/// Why a file with a directive that never ends, on [line], was left as it is
/// (#160).
String _unterminated(int line) =>
    'the directive on line $line never ends, a `;` or a quote is missing. '
    'It was left as it is.';

/// [path] as a node name: from [currentPath], `/`-separated, with no leading
/// slash.
String _relative(String currentPath, String path) => files
    .toPosix(path.replaceFirst(currentPath, ''))
    .replaceFirst(RegExp('^/'), '');

/// A directory the walk could not list, as the one line a user error gets. It
/// used to be a `PathAccessException` under a stack trace — a folder owned by
/// root inside `test/` was enough.
String _unlistable(String currentPath, FileSystemException e) =>
    'could not list '
    '${files.toPosix((e.path ?? '').replaceFirst(currentPath, ''))}: '
    '${e.osError?.message ?? e.message}';

/// Runs `dart fix` for `unused_import` over [projectPath].
///
/// `exitCode` is 0 to carry on, or an exit code to stop with. Under [readOnly]
/// it only reports: `--dry-run` and `--exit-if-changed` promise not to write,
/// and that promise has to cover the fixes too — `proposed` then says whether
/// a real run would have removed anything.
///
/// This shells out on purpose. Knowing an import is unused means resolving
/// every identifier in the file to the library that declares it — extension
/// methods and all — and the analyzer that ships with the SDK already does it
/// correctly. Reimplementing it on top of text matching would remove imports
/// that are in use.
///
/// [quiet] prints only what went wrong: `--extract` runs it on a folder of its
/// own (#312).
({int exitCode, bool proposed}) _removeUnusedImports(
  String projectPath, {
  required bool readOnly,
  bool quiet = false,
}) {
  final dart = _dartExecutable();
  final args = [
    'fix',
    // The SDK's telemetry off for this run only: a send that fails kills the
    // analysis server (#447). After the command, because an SDK as old as 3.0
    // takes it for a VM flag before it, and refuses it.
    '--suppress-analytics',
    readOnly ? '--dry-run' : '--apply',
    '--code=unused_import',
  ];

  if (!quiet) {
    stdout.writeln(
      '┏━━ ${readOnly ? 'Checking for' : 'Removing'} unused imports '
      '(${[dart.split(Platform.pathSeparator).last, ...args].join(' ')})',
    );
  }

  final ProcessResult result;
  try {
    result = Process.runSync(dart, args, workingDirectory: projectPath);
  } on ProcessException catch (e) {
    _error('could not run `dart fix`: ${e.message}');
    stderr.writeln('It needs the Dart SDK on PATH.');
    return (exitCode: 1, proposed: false);
  }

  final output = '${result.stdout}'.trim();
  if (output.isNotEmpty && !quiet) stdout.writeln(output);

  if (result.exitCode != 0) {
    stderr.writeln('${result.stderr}'.trim());
    _error(
      '`dart fix` failed. It needs a project that resolves — try '
      '`dart pub get` first.',
    );
    return (exitCode: result.exitCode, proposed: false);
  }
  // A dry run lists what it would do as "N proposed fix(es) in M file(s)".
  return (
    exitCode: 0,
    proposed: readOnly && RegExp(r'\d+ proposed fix').hasMatch(output),
  );
}

/// The `dart` binary to shell out to.
///
/// [Platform.resolvedExecutable] is the Dart VM when the tool runs through
/// `dart run`, which is the common case and the most reliable answer. Compiled
/// to an executable it is *this* binary instead, so fall back to PATH.
String _dartExecutable() {
  final resolved = Platform.resolvedExecutable;
  final name = resolved.split(Platform.pathSeparator).last.toLowerCase();
  return (name == 'dart' || name == 'dart.exe') ? resolved : 'dart';
}

/// The package [filePath] belongs to — the `name:` of the nearest
/// `pubspec.yaml` above it, short of [projectPath], whose package is
/// [rootName] — and the directory that pubspec sits in.
///
/// A monorepo's `packages/core/lib/a.dart` belongs to `core`. Sorted as the
/// root package's file, its own `package:core/` imports went under the Package
/// header, and running the tool inside `packages/core` — the way melos runs it
/// — moved them back under Project: the two runs undid each other. [names]
/// caches each directory's answer, null when it holds no named pubspec.
({String name, String root}) _owningPackage(
  String projectPath,
  String filePath,
  String rootName,
  Map<String, String?> names,
) {
  var dir = File(filePath).parent.path;
  while (dir.length > projectPath.length) {
    final name = names.putIfAbsent(dir, () => _pubspecName(dir));
    if (name != null) return (name: name, root: dir);
    dir = Directory(dir).parent.path;
  }
  return (name: rootName, root: projectPath);
}

/// The `name:` of the pubspec in [dir], or null when there is none, it does
/// not parse, or it names nothing.
String? _pubspecName(String dir) {
  final pubspec = File('$dir/pubspec.yaml');
  // A linked pubspec makes no package, as it makes none for the walk: it can
  // lead out of the project, and --sort-pubspec would write through it.
  if (FileSystemEntity.typeSync(pubspec.path, followLinks: false) !=
      FileSystemEntityType.file) {
    return null;
  }
  try {
    final name = (loadYaml(pubspec.readAsStringSync()) as YamlMap?)?['name'];
    return name is String && name.isNotEmpty ? name : null;
  } on Object {
    return null;
  }
}

/// The config the package in [dir] declares for itself — a
/// `tidy_imports.yaml` beside its pubspec, or a `tidy_imports:` block in it —
/// or null when it declares none and the root's applies. An empty block
/// declares none: it used to reset the package to the defaults (#154).
TidyConfig? _ownConfig(String dir) {
  final YamlMap pubspec;
  try {
    pubspec = loadYaml(File('$dir/pubspec.yaml').readAsStringSync()) as YamlMap;
  } on Object {
    return null;
  }
  final declared = File('$dir/tidy_imports.yaml').existsSync() ||
      pubspec['tidy_imports'] != null;
  return declared ? TidyConfig.load(dir, pubspec) : null;
}

/// Sorts one file's lines as the named package, under one config's options.
typedef _Sort = sort.ImportSortData Function(List<String>, String, String?);

/// Whether `flutter gen-l10n` writes [filePath], a file of the package at
/// [root]. With an `l10n.yaml` there, it writes `output-localization-file`
/// (`app_localizations.dart`) and one file per locale beside it
/// (`app_localizations_en.dart`) into `output-dir`, else `arb-dir`, else
/// `lib/l10n`. Those files have no generated header, and `flutter pub get`
/// writes them back, so a sort fought it in every CI run (#323). [stems]
/// keeps each root's answer.
bool _fromGenL10n(String root, String filePath, Map<String, String?> stems) {
  final stem = stems.putIfAbsent(root, () {
    final Map<Object?, Object?> options;
    try {
      final yaml = loadYaml(File('$root/l10n.yaml').readAsStringSync());
      options = yaml is Map ? yaml : const {};
    } on FileSystemException {
      return null;
    } on YamlException {
      return null;
    }
    String? read(String key) =>
        switch (options[key]) { final String value => value, _ => null };
    final dir = read('output-dir') ?? read('arb-dir') ?? 'lib/l10n';
    final file = read('output-localization-file') ?? 'app_localizations.dart';
    final path = [
      for (final segment in '$dir/$file'.split('/'))
        if (segment.isNotEmpty && segment != '.') segment,
    ].join('/');
    return '/${path.replaceFirst(RegExp(r'\.dart$'), '')}';
  });
  if (stem == null) return false;
  final relative = files.toPosix(filePath.replaceFirst(root, ''));
  // A locale file is the stem, `_` and a locale: `_en`, `_pt_BR`, `_zh_Hant`.
  return relative == '$stem.dart' ||
      relative.startsWith('${stem}_') &&
          RegExp(r'^[a-z]{2,3}(_[A-Za-z0-9]+)*\.dart$')
              .hasMatch(relative.substring(stem.length + 1));
}

/// [filePath] written relative to the `lib/` of the package in [packageRoot],
/// with `/` separators — or null when the file does not live under it.
///
/// Only a file inside `lib/` can be reached from another one by a relative
/// URI. A test or a script importing the package has to say `package:`, so
/// there is no relative form to rewrite to and the option simply does nothing
/// there.
String? _libRelativePath(String packageRoot, String filePath) {
  const lib = '/lib/';
  final relative = files.toPosix(filePath.replaceFirst(packageRoot, ''));
  return relative.startsWith(lib) ? relative.substring(lib.length) : null;
}

/// The Flutter web plugin registrant, generated and self-contained.
const _registrant = '/lib/generated_plugin_registrant.dart';

/// The files a tool writes that no header of [sort.isGenerated] tells: the
/// lockfiles, and what Flutter writes for the plugins of each platform.
///
/// shortcut: only these names; add one when someone reports it.
final _toolWritten = RegExp(r'(^|/)(pubspec\.lock|Podfile\.lock|'
    r'generated_plugins\.cmake|'
    r'(generated_plugin_registrant|GeneratedPluginRegistrant)\.\w+)$');

/// Prints what the project's own import graph says about it.
///
/// Returns the exit code: 1 when [failOnFindings] and something was found, so
/// `--report --exit-if-changed` can hold a line in CI, 0 otherwise. Also 1
/// when a file could not be read at all — a graph missing a node is missing
/// every edge that left it, which turns a crash into a wrong answer.
///
/// Discovery is the report's own and wider than the sorter's:
/// [files.reportDirectories] hold importers nobody wants reformatted.
/// [patterns] and [ignoreMatchers] narrow what is *printed*, never what is
/// *read* — a filter that removed nodes also removed their edges, and
/// everything they imported looked dead.
///
/// With [since], a git ref, it prints only what changed since the commit
/// [since] and HEAD share, and fails only on the findings added (#298).
///
/// With [short], its JSON document is the [shortReport] of it (#435).
Future<int> _report(
  String currentPath,
  String packageName,
  YamlMap pubspec, {
  required List<String> patterns,
  required List<String> includeFiles,
  required List<String> members,
  required List<RegExp> ignoreMatchers,
  required List<String> reportRoots,
  required List<ForbiddenImport> forbiddenImports,
  required List<String> ignoredDependencies,
  required bool failOnFindings,
  required String format,
  required bool short,
  required int featureDepth,
  required String? sharedFolder,
  required String? since,
}) async {
  final text = format == 'text';
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }

  if (scanned.isEmpty) {
    final dirs = [...files.standardDirectories, ...files.reportDirectories];
    if (text) {
      stdout.writeln('┏━━ Reading the import graph');
      stdout.writeln('┗━━ ${'!'.yellow()} No Dart files under '
          '${dirs.join(', ')} — nothing to report');
    } else {
      // The artifact is the whole of stdout, so the sentence goes elsewhere —
      // and the artifact is still written, empty: `| jq .` on nothing fails,
      // on a report with no files it does not.
      stderr.writeln('No Dart files under ${dirs.join(', ')} — nothing to '
          'report.');
      const empty = ImportGraph({});
      final document = reportJson(
        empty,
        packageName: packageName,
        files: const [],
        cycles: const [],
        cuts: const [],
        unreachable: const [],
        featureDepth: featureDepth,
        // Every other document carries the key; a consumer reading it should
        // not have to special-case a project with nothing to scan.
        dependencies: const {
          'unused': <String>[],
          'devOnly': <Object>[],
          'testOnly': <Object>[],
        },
      );
      if (format == 'json') {
        _putReport(short ? shortReport(document) : document);
      } else {
        stdout.write(switch (format) {
          'dot' => toDot(empty, nodes: const [], cycles: const []),
          'sarif' => '${const JsonEncoder.withIndent('  ').convert(
              reportSarif(empty,
                  root: currentPath, cycles: const [], unreachable: const []),
            )}\n',
          _ => toMermaid(empty, nodes: const [], cycles: const []),
        });
      }
    }
    if (failOnFindings) {
      _error(
          '--exit-if-changed with nothing to check. Run from the project '
          'root.',
          label: '🚨 ');
      return 1;
    }
    return 0;
  }

  // Positional patterns, report_roots and forbidden_imports were compiled
  // once already in main(); a bad one has exited by now, so none can throw.
  final scopeMatchers = files.filePatterns(currentPath, patterns);
  final rootMatchers = files.compilePatterns(reportRoots, 'report_roots entry');
  final rules = [for (final rule in forbiddenImports) rule.compile()];

  bool inScope(String path) =>
      (scopeMatchers.isEmpty ||
          scopeMatchers.any((m) => m.hasMatch('/$path'))) &&
      !ignoreMatchers.any((m) => m.hasMatch('/$path'));

  // What the report finds in the project at [root]: the working tree, or the
  // tree at --since, read under the same config and patterns.
  _Read? find(
    String root,
    String packageName,
    YamlMap pubspec,
    Map<String, File> scanned,
    List<String> members,
  ) {
    final generated = <String>{};
    final read =
        _readGraph(root, packageName, scanned, members, generated: generated);
    if (read == null) return null;
    final (:graph, :directives, :mains, :packages) = read;

    final roots = _roots(
        graph, directives, mains, packages, pubspec, packageName, rootMatchers);
    // Tarjan runs once: the drawings colour every cycle, the text lists the
    // groups that touch the scope.
    final cycles = graph.cycles();

    // The same directives, read against pubspec.yaml. A directory with a
    // pubspec of its own — a sub-package, an example app — answers to that
    // one.
    final audit = auditDependencies(
      pubspec,
      directivesByFile: directives,
      ignored: ignoredDependencies,
      otherPackages: [
        ...packages.keys,
        for (final dir in files.reportDirectories)
          if (File('$root/$dir/pubspec.yaml').existsSync()) dir,
      ],
    );
    return (
      graph: graph,
      directives: directives,
      scope: directives.keys.where(inScope).toList(),
      cycles: cycles,
      generated: generated,
      untested: _untested(graph, directives, packageName,
          packages: _subPackages(root, scanned.keys, members, apps: true),
          generated: generated,
          ignoreMatchers: ignoreMatchers),
      found: (
        cycles: cycles.where((g) => g.any(inScope)).toList(),
        // Narrowed by the importer: the import is written in that file.
        forbidden:
            graph.forbidden(rules).where((edge) => inScope(edge.$1)).toList(),
        dead: graph.unreachable(roots: roots).where(inScope).toList(),
        // A pattern narrows the files printed: a dev-only package is reported
        // where an in-scope file imports it. An unused or a test-only
        // dependency is about what nothing that ships imports — it belongs to
        // the package — so it is always reported whole.
        dependencies: DependencyAudit(
          audit.unused,
          {
            for (final entry in audit.devOnly.entries)
              if (entry.value.any(inScope))
                entry.key: entry.value.where(inScope).toList(),
          },
          audit.testOnly,
        ),
        // A warning, as an unused dependency is: it never fails a run.
        misplaced: _misplaced(root, graph,
            depth: featureDepth,
            roots: roots,
            inScope: inScope,
            rules: rules,
            sharedFolder: sharedFolder,
            cycles: cycles),
        coupling: graph.coupling(featureDepth),
      ),
    );
  }

  final now = find(currentPath, packageName, pubspec, scanned, members);
  if (now == null) return 1;
  final (
    :graph,
    :directives,
    :scope,
    :cycles,
    :generated,
    :untested,
    found: report
  ) = now;
  final (
    cycles: groups,
    :forbidden,
    :dead,
    :dependencies,
    :misplaced,
    coupling: _,
  ) = report;

  // The same report on the tree at the ref, from a temporary folder deleted
  // before anything is printed.
  ({
    String commit,
    ImportGraph graph,
    _Findings added,
    _Findings fixed,
    List<_FeatureChange> features,
  })? change;
  if (since != null) {
    final base = await _treeAt(currentPath, since, graph);
    if (base == null) return 1;
    final root = base.dir.path;
    final _Read? before;
    try {
      Object? yaml;
      try {
        yaml = loadYaml(File('$root/pubspec.yaml').readAsStringSync());
      } on Object {
        // A project with no pubspec at the ref had nothing to find there.
      }
      final pubspecThen = yaml is YamlMap ? yaml : YamlMap();
      final membersThen = _workspaceMembers(root, pubspecThen['workspace']);
      before = find(root, _pubspecName(root) ?? packageName, pubspecThen,
          _importers(root, includeFiles, membersThen), membersThen);
    } on FileSystemException catch (e) {
      _error(_unlistable(root, e));
      return 1;
    } finally {
      base.dir.deleteSync(recursive: true);
    }
    if (before == null) return 1;
    final (:added, :fixed) = _compare(now, before);
    change = (
      commit: base.commit,
      graph: before.graph,
      added: added,
      fixed: fixed,
      features: _featureChanges(graph, before.graph, featureDepth),
    );
  }

  final findings = _failing(change?.added ?? report);

  // Where to start on a cycle between features (#307). It reads the cycle's
  // files again, for the lines the graph does not keep.
  ImportCut? cutOf(List<String> group) => cheapestCut(graph, group,
      featureDepth: featureDepth,
      generated: generated,
      directivesOf: (path) =>
          sort.directiveSources(_lines(currentPath, path) ?? const []));

  // A drawing is of the library — what the architecture is made of. Tests,
  // tools and examples still count as importers above; drawn, they would bury
  // it.
  final drawn = scope.where(graph.isLibraryFile);
  switch (format) {
    case 'json':
      final document = reportJson(
        graph,
        packageName: packageName,
        files: scope,
        cycles: groups,
        unreachable: dead,
        featureDepth: featureDepth,
        dependencies: dependencies.toJson(),
        forbidden: forbidden,
        misplaced: [for (final file in misplaced) _misplacedJson(file)],
        untested: untested,
        cuts: [for (final group in groups) cutOf(group)],
      );
      // A key of its own, so every other key keeps its meaning.
      if (change != null) {
        document['since'] = {
          'ref': since,
          'commit': change.commit,
          'new': _findingsJson(change.added, cutOf: cutOf),
          'fixed': _findingsJson(change.fixed),
          'features': [
            for (final (:name, :before, :after) in change.features)
              {
                'name': name,
                'before': _couplingJson(before),
                'after': _couplingJson(after),
              },
          ],
        };
      }
      _putReport(short ? shortReport(document) : document);
    case 'sarif':
      // Under --since, only what the change added, for code scanning to mark.
      final shown = change?.added ?? report;
      stdout.writeln(const JsonEncoder.withIndent('  ').convert(reportSarif(
        graph,
        root: currentPath,
        cycles: shown.cycles,
        unreachable: shown.dead,
        forbidden: shown.forbidden,
        devOnly: shown.dependencies.devOnly,
        misplaced: {
          for (final file in shown.misplaced) file.path: _whyMisplaced(file),
        },
        cuts: [for (final group in shown.cycles) cutOf(group)],
      )));
    case 'dot':
      stdout.write(toDot(
        graph,
        nodes: drawn,
        unreachable: dead.toSet(),
        featureDepth: featureDepth,
        cycles: cycles,
        forbidden: forbidden.toSet(),
      ));
    case 'mermaid':
      final mermaid = toMermaid(
        graph,
        nodes: drawn,
        unreachable: dead.toSet(),
        featureDepth: featureDepth,
        cycles: cycles,
        forbidden: forbidden.toSet(),
      );
      final edges = drawnEdges(graph, drawn);
      final past = edges > mermaidEdgeLimit
          ? '$edges edges is past the $mermaidEdgeLimit'
          : mermaid.length > mermaidTextLimit
              ? '${mermaid.length} characters is past the $mermaidTextLimit'
              : null;
      if (past != null) {
        _warn('$past Mermaid draws by default — GitHub shows an error box '
            'instead of the diagram. Narrow it with a pattern (e.g. '
            '"lib/features/auth/"), or use --format=dot.');
      }
      stdout.write(mermaid);
    case _ when change != null:
      _printSince(since!, graph, change.graph, change.added, change.fixed,
          features: change.features, cutOf: cutOf, findings: findings);
    default:
      _printReport(
        graph,
        files: directives.length,
        groups: groups,
        forbidden: rules.isEmpty ? null : forbidden,
        dead: dead,
        dependencies: dependencies,
        misplaced: misplaced,
        untested: untested,
        scope: scope,
        featureDepth: featureDepth,
        cutOf: cutOf,
        findings: findings,
      );
  }

  // A pattern with a typo, or an ignored_files entry that takes everything,
  // left nothing in scope and the gate passed with check marks (#111), as the
  // sort did before #64. Files named one by one are an answer (#91).
  final onlyFiles = patterns.isNotEmpty &&
      patterns.every((arg) => files.projectRelative(currentPath, arg) != null);
  if (failOnFindings && scope.isEmpty && !onlyFiles) {
    _error(
        '--exit-if-changed with no file in scope. Check the patterns and '
        'ignored_files.',
        label: '\n🚨 ');
    return 1;
  }
  if (failOnFindings && findings > 0) {
    stderr.writeln('\n🚨 $findings ${change == null ? '' : 'new '}'
        '${findings == 1 ? 'finding' : 'findings'} in the imports'
        '${change == null ? '' : ' since $since'}. Failing because '
        '--exit-if-changed was passed.');
    return 1;
  }
  return 0;
}

/// What `--report` finds and prints, or what a change added to it or fixed
/// (#298): the cycles that touch the scope, the imports a rule forbids, the
/// files no entry point reaches, the dependency audit, the files in another
/// feature's folder and the pairs of features one imports from the other.
typedef _Findings = ({
  List<List<String>> cycles,
  List<(String, String)> forbidden,
  List<String> dead,
  DependencyAudit dependencies,
  List<_Misplaced> misplaced,
  List<Coupling> coupling,
});

/// A project as `--report` reads it: its graph, each file's URIs, the files
/// in scope, every cycle, the generated files, the library files no test
/// reaches, in scope or not, and what it finds.
typedef _Read = ({
  ImportGraph graph,
  Map<String, List<String>> directives,
  List<String> scope,
  List<List<String>> cycles,
  Set<String> generated,
  List<String> untested,
  _Findings found,
});

/// How many of [found] fail `--report --exit-if-changed`. An unused or a
/// test-only dependency, a misplaced file and the coupling are warnings.
int _failing(_Findings found) =>
    found.cycles.length +
    found.forbidden.length +
    found.dead.length +
    found.dependencies.findings;

/// What [now] finds that [before] did not, and what [before] found that [now]
/// does not (#298). A finding is the same when it names the same files, or
/// the same package: an import cycle counts as added unless one cycle
/// [before] held all its files, so one that grew or merged is added and one
/// that shrank or split is not; and as fixed only when none of its files is
/// in a cycle [now]. A renamed file's findings are added and fixed.
({_Findings added, _Findings fixed}) _compare(_Read now, _Read before) {
  _Findings minus(_Findings a, _Findings b, bool Function(List<String>) kept) {
    List<T> left<T>(List<T> mine, List<T> theirs, Object? Function(T) key) {
      final keys = {for (final item in theirs) key(item)};
      return [
        for (final item in mine)
          if (!keys.contains(key(item))) item,
      ];
    }

    Map<String, List<String>> leftOf(
      Map<String, List<String>> mine,
      Map<String, List<String>> theirs,
    ) =>
        {
          for (final entry in mine.entries)
            if (!theirs.containsKey(entry.key)) entry.key: entry.value,
        };

    return (
      cycles: [
        for (final group in a.cycles)
          if (!kept(group)) group,
      ],
      forbidden: left(a.forbidden, b.forbidden, (edge) => edge),
      dead: left(a.dead, b.dead, (path) => path),
      dependencies: DependencyAudit(
        left(a.dependencies.unused, b.dependencies.unused, (name) => name),
        leftOf(a.dependencies.devOnly, b.dependencies.devOnly),
        leftOf(a.dependencies.testOnly, b.dependencies.testOnly),
      ),
      misplaced: left(a.misplaced, b.misplaced, (file) => file.path),
      coupling: left(a.coupling, b.coupling, (pair) => (pair.from, pair.to)),
    );
  }

  final then = [for (final group in before.cycles) group.toSet()];
  final cycling = {for (final group in now.cycles) ...group};
  return (
    added: minus(now.found, before.found,
        (group) => then.any((old) => old.containsAll(group))),
    fixed:
        minus(before.found, now.found, (group) => group.any(cycling.contains)),
  );
}

/// A feature whose imports in or out a change altered (#314), [before] null
/// when it was not there at the ref and [after] when it is gone.
typedef _FeatureChange = ({
  String name,
  FeatureMetrics? before,
  FeatureMetrics? after,
});

/// The features at [depth] whose imports in or out differ between [before] and
/// [now], by name. One that is only in one of them counts as having none in the
/// other.
List<_FeatureChange> _featureChanges(
  ImportGraph now,
  ImportGraph before,
  int depth,
) {
  final then = {for (final f in before.features(depth)) f.name: f};
  final today = {for (final f in now.features(depth)) f.name: f};
  return [
    for (final name in {...then.keys, ...today.keys}.toList()..sort())
      if ((then[name]?.afferent ?? 0) != (today[name]?.afferent ?? 0) ||
          (then[name]?.efferent ?? 0) != (today[name]?.efferent ?? 0))
        (name: name, before: then[name], after: today[name]),
  ];
}

/// One side of a [_FeatureChange] in the JSON of `--report --since`, each key
/// as `metrics.features` has it.
Map<String, Object?>? _couplingJson(FeatureMetrics? feature) => feature == null
    ? null
    : {
        'afferent': feature.afferent,
        'efferent': feature.efferent,
        'instability': feature.instability,
      };

/// The import cycle [group] as the text report prints it: a walk along the
/// imports of [graph] back to its first file.
String _cycleLine(ImportGraph graph, List<String> group) {
  final walk = graph.cycleWalk(group);
  final rest = group.length - walk.length;
  return '${walk.join(' → ')} → ${walk.first}'
      '${rest > 0 ? '  (+$rest more in this group)' : ''}';
}

/// The lines under [_cycleLine] that say where to cut: the features, then
/// each import to cut. None for a cycle inside one feature.
List<String> _cutLines(ImportCut? cut) => [
      if (cut != null) ...[
        describeCut(cut),
        for (final (:path, :line) in cut.directives) '  $path:$line',
      ],
    ];

/// [file] in the JSON of `--report`.
Map<String, Object?> _misplacedJson(_Misplaced file) => {
      'path': file.path,
      'rule': file.rule,
      'suggestedPath': file.suggestedPath,
      'importers': file.importers,
    };

/// [found] in the JSON of `--report --since`, each key written as the
/// report's own key of that name is (#298). [cutOf] is given for what is still
/// there to cut, not for what was fixed.
Map<String, Object?> _findingsJson(
  _Findings found, {
  ImportCut? Function(List<String> group)? cutOf,
}) =>
    {
      'cycles': found.cycles,
      if (cutOf != null)
        'cuts': [for (final group in found.cycles) cutJson(cutOf(group))],
      'forbidden': [
        for (final (from, to) in found.forbidden) {'from': from, 'to': to},
      ],
      'unreachable': found.dead,
      'misplaced': [for (final file in found.misplaced) _misplacedJson(file)],
      'dependencies': found.dependencies.toJson(),
      'coupling': [
        for (final pair in found.coupling)
          {'from': pair.from, 'to': pair.to, 'edges': pair.edges},
      ],
    };

/// The text form of `--report --since` (#298): what the change since [ref]
/// added, then what it fixed, each cycle walked in its own graph, [now] or
/// [before], and each added one with its [cutOf], then the coupling of the
/// [features] it altered, as information. [findings] is how many of [added]
/// fail the run.
void _printSince(
  String ref,
  ImportGraph now,
  ImportGraph before,
  _Findings added,
  _Findings fixed, {
  required List<_FeatureChange> features,
  required ImportCut? Function(List<String> group) cutOf,
  required int findings,
}) {
  stdout.writeln('┏━━ What this change does to the import graph '
      '(since $ref)');
  final red = '✖'.red();
  final yellow = '!'.yellow();
  for (final (found, graph, gone) in [
    (added, now, false),
    (fixed, before, true),
  ]) {
    void say(String mark, int count, String one, String many,
        Iterable<String> lines) {
      if (count == 0) return;
      final what = '$count ${count == 1 ? one : many}';
      stdout
          .writeln(gone ? '┃  ${'✔'.green()} Fixed: $what' : '┃  $mark $what:');
      for (final line in lines) {
        stdout.writeln('┃     $line');
      }
    }

    final fresh = gone ? '' : 'new ';
    final (:cycles, :forbidden, :dead, :dependencies, :misplaced, :coupling) =
        found;
    say(red, cycles.length, '${fresh}import cycle', '${fresh}import cycles', [
      for (final group in cycles) ...[
        _cycleLine(graph, group),
        if (!gone) ..._cutLines(cutOf(group)),
      ],
    ]);
    say(
        red,
        forbidden.length,
        '${fresh}import that breaks a forbidden_imports rule',
        '${fresh}imports that break a forbidden_imports rule',
        [for (final (from, to) in forbidden) '$from → $to']);
    say(yellow, dead.length, '${fresh}file no entry point reaches',
        '${fresh}files no entry point reaches', dead);
    say(
        red,
        dependencies.devOnly.length,
        '${fresh}dev dependency imported under lib/, bin/ or hook/',
        '${fresh}dev dependencies imported under lib/, bin/ or hook/', [
      for (final MapEntry(key: name, value: importers)
          in dependencies.devOnly.entries)
        '$name — ${importers.join(', ')}',
    ]);
    say(
        yellow,
        dependencies.unused.length,
        '${fresh}dependency nothing imports',
        '${fresh}dependencies nothing imports',
        dependencies.unused);
    say(
        yellow,
        dependencies.testOnly.length,
        '${fresh}dependency only tests and tools import',
        '${fresh}dependencies only tests and tools import', [
      for (final MapEntry(key: name, value: importers)
          in dependencies.testOnly.entries)
        '$name — ${importers.join(', ')}',
    ]);
    say(yellow, misplaced.length, "${fresh}file in another feature's code",
        "${fresh}files in another feature's code", [
      for (final file in misplaced) ...[
        '${file.path}   ${_whyMisplaced(file)}',
        if (file.suggestedPath case final to? when !gone)
          '  dart run tidy_imports --move ${file.path} $to',
      ],
    ]);
    say(yellow, coupling.length, '${fresh}dependency between features',
        '${fresh}dependencies between features', [
      for (final pair in coupling) '${pair.from} → ${pair.to}',
    ]);
  }
  if (features.isNotEmpty) {
    stdout.writeln('┃  ${features.length} '
        '${features.length == 1 ? 'feature' : 'features'} whose imports '
        'in or out changed:');
    for (final (:name, before: was, after: now) in features) {
      String instability(FeatureMetrics? f) =>
          f?.instability?.toStringAsFixed(2) ?? '—';
      final changed = [
        for (final (what, old, current) in [
          ('instability', instability(was), instability(now)),
          ('in', '${was?.afferent ?? 0}', '${now?.afferent ?? 0}'),
          ('out', '${was?.efferent ?? 0}', '${now?.efferent ?? 0}'),
        ])
          if (old != current) '$what $old → $current',
      ];
      stdout.writeln('┃     $name: ${changed.join(', ')}');
    }
  }
  stdout.writeln('┗━━ ${findings == 0 ? '✔'.green() : '✖'.red()} '
      '$findings new ${findings == 1 ? 'finding' : 'findings'}');
}

/// The files `--report` walks from to find the dead ones.
///
/// An entry point is unreferenced by definition. A package that is not an
/// app is a library, whose public surface is every file outside lib/src (pub
/// convention) and is imported by consumers, not by itself.
Set<String> _roots(
  ImportGraph graph,
  Map<String, List<String>> directives,
  Set<String> mains,
  Map<String, String> packages,
  YamlMap pubspec,
  String packageName,
  List<RegExp> rootMatchers,
) {
  final isApp = isAppPackage(pubspec, directives.keys);
  final roots = <String>{
    'lib/main.dart',
    'lib/$packageName.dart',
    _registrant.substring(1),
    ...mains,
    for (final entry in packages.entries) ...[
      '${entry.key}/lib/${entry.value}.dart',
      '${entry.key}/lib/main.dart',
    ],
  };
  final flavourMain = RegExp(r'^(?:.*/)?lib/main_[a-z0-9_]+\.dart$');
  for (final path in directives.keys) {
    final libRoot = libraryRoot(path, graph.packages);
    if (libRoot == null) continue;
    if (flavourMain.hasMatch(path)) roots.add(path);
    // A sub-package's app-ness is unknown; treating it as a library is the
    // conservative side, since it reports less.
    final isLibrary = libRoot != 'lib/' || !isApp;
    if (isLibrary && !path.startsWith('${libRoot}src/')) roots.add(path);
    if (rootMatchers.any((m) => m.hasMatch('/$path'))) roots.add(path);
  }
  return roots;
}

/// The files under a `lib/` of [graph] that no file under a `test/` or an
/// `integration_test/` reaches, at any depth (#306), by path: the reverse of
/// `--affected`. Reached is not tested, so the list is a lower bound.
///
/// [packages] is every sub-package, an `example/` app's included: a plugin's
/// integration tests live there and reach the plugin through the app, which
/// [graph] cannot resolve. Left out: [generated] files, the registrant, whose
/// header is its own, and what [ignoreMatchers] match.
List<String> _untested(
  ImportGraph graph,
  Map<String, List<String>> directives,
  String packageName, {
  required Map<String, String> packages,
  required Set<String> generated,
  required List<RegExp> ignoreMatchers,
}) {
  final whole = packages.keys.every(graph.packages.containsKey)
      ? graph
      : ImportGraph.build(directives, packageName, packages: packages);
  final testFolders = _testFolders(whole.packages.keys);
  final reached = whole.reachable(
      directives.keys.where((path) => testFolders.any(path.startsWith)));
  return [
    for (final path in directives.keys.toList()..sort())
      if (graph.isLibraryFile(path) &&
          !reached.contains(path) &&
          !generated.contains(path) &&
          '/$path' != _registrant &&
          !ignoreMatchers.any((m) => m.hasMatch('/$path')))
        path,
  ];
}

/// A file `--report` finds in another feature's folder (#139): [rule] is
/// `elsewhere` or `shared`, [features] the last folder of each feature whose
/// files import it, those that compose other features aside, and
/// [suggestedPath] where `--move` should take it, null
/// for a shared file when no `shared_folder` is set, when the path is taken
/// and when it is outside the file's own `lib/`.
typedef _Misplaced = ({
  String path,
  String rule,
  String? suggestedPath,
  List<String> importers,
  List<String> features,
});

/// Files that live in another feature's code (#139), at feature [depth]: one
/// that no file of its own feature imports and files of exactly one other
/// feature do (`elsewhere`: the same path under that feature), and one that
/// files of two or more other features import (`shared`: the same path under
/// [sharedFolder], when it is set). Only importers in the file's own `lib/`
/// count, and of those outside its own feature, none that imports two or more
/// other features. Left out: [roots], files out of [inScope], files outside
/// every feature, generated files, a barrel that only exports, a file that
/// owns a part outside its folder, a move one of [rules] would newly forbid,
/// and a file in one of [cycles] with files of the folder it would move into.
/// A part is left out too: its owner imports it from its own feature.
List<_Misplaced> _misplaced(
  String currentPath,
  ImportGraph graph, {
  required int depth,
  required Set<String> roots,
  required bool Function(String path) inScope,
  required List<(RegExp, RegExp)> rules,
  required String? sharedFolder,
  required List<List<String>> cycles,
}) {
  // Null for a file directly in a lib/ or lib/src/, which is in no feature.
  String? featureOf(String path) {
    final feature = graph.featureOf(path, depth);
    return feature == graph.featureOf(path, 0) ? null : feature;
  }

  bool forbids(String from, String to) =>
      rules.any((rule) => rule.forbids(from, to));

  // A file that imports two or more other features, such as a router or a DI
  // file, wires them together: it says nothing about where they belong. The
  // shared folder and another package's files are not features to wire.
  final composing = <String, bool>{};
  bool composes(String file) => composing[file] ??= {
        for (final target in graph.edges[file]!)
          if (libraryRoot(target, graph.packages) ==
                  libraryRoot(file, graph.packages) &&
              (sharedFolder == null || !target.startsWith('$sharedFolder/')))
            featureOf(target),
      }.difference({null, featureOf(file)}).length >
      1;

  final importers = graph.importers;

  final cycleOf = {
    for (final group in cycles)
      for (final file in group) file: group,
  };

  final found = <_Misplaced>[];
  final claimed = <String>{};
  for (final path in graph.edges.keys.toList()..sort()) {
    final own = featureOf(path);
    if (own == null || roots.contains(path) || !inScope(path)) continue;
    if (sharedFolder != null && path.startsWith('$sharedFolder/')) continue;
    final root = libraryRoot(path, graph.packages);
    // Tests and files outside a feature use a file wherever it is, and
    // another package uses its public API (#286).
    final users = [
      for (final file in importers[path] ?? const <String>{})
        if (featureOf(file) != null &&
            libraryRoot(file, graph.packages) == root)
          file,
    ]..sort();
    // A file that composes other features is left out, or a router sent every
    // page into its own folder (#287), and hid the one feature that does use
    // a file (#318). In the file's own feature it still keeps the file there.
    final features = {
      for (final file in users)
        if (featureOf(file) == own || !composes(file)) featureOf(file)!,
    };
    final others = features.difference({own});
    final String rule;
    final String? into;
    if (others.length == 1 && !features.contains(own)) {
      rule = 'elsewhere';
      into = others.single;
    } else if (others.length > 1) {
      rule = 'shared';
      into = sharedFolder;
    } else {
      continue;
    }
    // A move does not break a cycle. With files where it would go, the cycle
    // is what to fix, and a finding already: two files that import each other
    // across features were each sent into the other's feature (#254).
    if (into != null &&
        (cycleOf[path] ?? const []).any((file) => file.startsWith('$into/'))) {
      continue;
    }
    final at = into == null ? null : '$into${path.substring(own.length)}';
    // A --move out of the file's own lib/ breaks its package (#286).
    final to =
        at != null && libraryRoot(at, graph.packages) == root ? at : null;
    // The suggestion must not add a finding.
    bool breaksRule(String to) =>
        users.any((file) => forbids(file, to) && !forbids(file, path)) ||
        graph.edges[path]!
            .any((target) => forbids(to, target) && !forbids(path, target));
    if (to != null && breaksRule(to)) continue;
    final lines = const LineSplitter().convert(utf8.decode(
        File('$currentPath/$path').readAsBytesSync(),
        allowMalformed: true));
    if (sort.isGenerated(lines) || sort.onlyExports(lines)) continue;
    // --move takes along only the parts in the file's own folder (#279).
    final dir = path.substring(0, path.lastIndexOf('/') + 1);
    final parts = [
      for (final uri in sort.partUris(lines))
        resolveUri(uri,
            from: path,
            packageName: graph.packages['']!,
            packages: graph.packages),
    ];
    if (parts.any((part) =>
        part == null ||
        !part.startsWith(dir) ||
        part.contains('/', dir.length))) {
      continue;
    }
    // --move never writes over a file, so a target already there, or taken
    // by an earlier suggestion, gets no command (#246), nor does a file whose
    // parts would land on one.
    final targets = to == null
        ? const <String>[]
        : [
            to,
            for (final part in parts)
              to.substring(0, to.lastIndexOf('/') + 1) +
                  part!.substring(dir.length),
          ];
    final free = to != null &&
        targets.every((target) =>
            !claimed.contains(target) &&
            FileSystemEntity.typeSync('$currentPath/$target',
                    followLinks: false) ==
                FileSystemEntityType.notFound);
    if (free) claimed.addAll(targets);
    found.add((
      path: path,
      rule: rule,
      suggestedPath: free ? to : null,
      importers: users,
      features: [for (final f in features) f.split('/').last]..sort(),
    ));
  }
  return found;
}

/// Who uses [file], in the words `--report` prints: `only checkout uses it`.
String _whyMisplaced(_Misplaced file) {
  final names = file.features;
  return names.length == 1
      ? 'only ${names.single} uses it'
      : '${names.take(names.length - 1).join(', ')} and ${names.last} use it';
}

/// The text form of `--report`: findings first, then what the graph says
/// about the shape of the code.
void _printReport(
  ImportGraph graph, {
  required int files,
  required List<List<String>> groups,
  required List<(String, String)>? forbidden,
  required List<String> dead,
  required DependencyAudit dependencies,
  required List<_Misplaced> misplaced,
  required List<String> untested,
  required List<String> scope,
  required int featureDepth,
  required ImportCut? Function(List<String> group) cutOf,
  required int findings,
}) {
  stdout.writeln('┏━━ Reading the import graph of ${_plural(files, 'file')}');

  if (groups.isEmpty) {
    stdout.writeln('┃  ${'✔'.green()} No import cycles');
  } else {
    stdout.writeln('┃  ${'✖'.red()} ${groups.length} '
        '${groups.length == 1 ? 'group' : 'groups'} of files that import '
        'each other:');
    for (final group in groups) {
      for (final line in [
        _cycleLine(graph, group),
        ..._cutLines(cutOf(group)),
      ]) {
        stdout.writeln('┃     $line');
      }
    }
  }

  // Null when no rule is configured: nothing was checked, so nothing is said.
  if (forbidden != null) {
    if (forbidden.isEmpty) {
      stdout.writeln('┃  ${'✔'.green()} No import breaks a forbidden_imports '
          'rule');
    } else {
      stdout.writeln('┃  ${'✖'.red()} ${forbidden.length} '
          '${forbidden.length == 1 ? 'import breaks' : 'imports break'} a '
          'forbidden_imports rule:');
      for (final (from, to) in forbidden) {
        stdout.writeln('┃     $from → $to');
      }
    }
  }

  if (dead.isEmpty) {
    stdout.writeln('┃  ${'✔'.green()} Every file under lib/ is reachable '
        'from an entry point');
  } else {
    stdout.writeln('┃  ${'!'.yellow()} ${dead.length} '
        '${dead.length == 1 ? 'file' : 'files'} no entry point reaches:');
    for (final path in dead) {
      stdout.writeln('┃     $path');
    }
    stdout.writeln('┃     (build_runner, reflection and dynamic loading are '
        'invisible here — read before deleting)');
  }

  // A package and the first files that import it, one line each.
  void printImporters(Map<String, List<String>> importers) {
    for (final entry in importers.entries) {
      final shown = entry.value.take(3).join(', ');
      final more =
          entry.value.length > 3 ? ' (+${entry.value.length - 3} more)' : '';
      stdout.writeln('┃     ${entry.key} — $shown$more');
    }
  }

  final unused = dependencies.unused;
  final devOnly = dependencies.devOnly;
  final testOnly = dependencies.testOnly;
  if (unused.isEmpty && devOnly.isEmpty && testOnly.isEmpty) {
    stdout.writeln('┃  ${'✔'.green()} pubspec.yaml agrees with the imports');
  }
  if (unused.isNotEmpty) {
    stdout.writeln('┃  ${'!'.yellow()} ${unused.length} '
        '${unused.length == 1 ? 'dependency' : 'dependencies'} in pubspec.yaml '
        'nothing imports:');
    for (final package in unused) {
      stdout.writeln('┃     $package');
    }
    stdout.writeln('┃     (a font, a code generator or a platform plugin is '
        'used without an import — keep it with ignored_dependencies)');
  }
  if (devOnly.isNotEmpty) {
    stdout.writeln('┃  ${'✖'.red()} ${devOnly.length} '
        '${devOnly.length == 1 ? 'package' : 'packages'} imported under lib/, '
        'bin/ or hook/ but declared only in dev_dependencies:');
    printImporters(devOnly);
    stdout.writeln('┃     (it builds here, where dev dependencies resolve; '
        'nobody who depends on this package can — move it to dependencies)');
  }
  if (testOnly.isNotEmpty) {
    stdout.writeln('┃  ${'!'.yellow()} ${testOnly.length} '
        '${testOnly.length == 1 ? 'dependency' : 'dependencies'} only tests '
        'and tools import:');
    printImporters(testOnly);
    stdout.writeln('┃     (nothing under lib/, bin/ or hook/ imports it, yet '
        'every package that depends on this one resolves it — move it to '
        'dev_dependencies)');
  }

  if (misplaced.isNotEmpty) {
    stdout.writeln('┃  ${'!'.yellow()} ${misplaced.length} '
        '${misplaced.length == 1 ? 'file lives' : 'files live'} in another '
        "feature's code:");
    final width = misplaced.fold(0, (w, file) => max(w, file.path.length));
    for (final file in misplaced) {
      stdout.writeln(
          '┃     ${file.path.padRight(width)}   ${_whyMisplaced(file)}');
      if (file.suggestedPath case final to?) {
        stdout.writeln('┃       dart run tidy_imports --move ${file.path} $to');
      }
    }
  }

  _printMetrics(graph, scope: scope, untested: untested, depth: featureDepth);

  // An unused or a test-only dependency is said, but it is a warning: it
  // never fails --exit-if-changed — a font or a plugin is used without an
  // import, and a test-only one costs consumers a download, not a build. A
  // file in another feature's folder still builds.
  final warnings = unused.length + testOnly.length + misplaced.length;
  stdout.writeln('┗━━ ${findings == 0 ? '✔'.green() : '•'} '
      '$findings ${findings == 1 ? 'finding' : 'findings'}'
      '${warnings == 0 ? '' : ', $warnings ${warnings == 1 ? 'warning' : 'warnings'}'}');
}

/// The ranked lists and the feature coupling. Informational: none of it is a
/// finding, so none of it fails `--exit-if-changed`.
void _printMetrics(
  ImportGraph graph, {
  required List<String> scope,
  required List<String> untested,
  required int depth,
}) {
  const top = 5, shownUntested = 10;
  final inScope = scope.toSet();

  void list(String title, Map<String, int> counts) {
    final shown = ranked(counts, scope: inScope, top: top);
    if (shown.isEmpty) return;
    final width = '${shown.first.value}'.length;
    stdout.writeln('┃  $title');
    for (final entry in shown) {
      stdout.writeln('┃     ${'${entry.value}'.padLeft(width)}  ${entry.key}');
    }
  }

  list('Most imported:', graph.fanIn());
  list('Imports the most:', graph.fanOut());

  final missed = untested.where(inScope.contains).toList();
  if (missed.isEmpty) {
    stdout.writeln('┃  ${'✔'.green()} 0 files no test reaches');
  } else {
    stdout.writeln('┃  ${_plural(missed.length, 'file')} no test reaches:');
    for (final path in missed.take(shownUntested)) {
      stdout.writeln('┃     $path');
    }
    if (missed.length > shownUntested) {
      stdout.writeln('┃     (+${missed.length - shownUntested} more — '
          '--format=json lists them all)');
    }
    stdout.writeln('┃     (a file a test reaches may still be untested — '
        'dart test --coverage measures coverage)');
  }

  final features = graph.features(depth);
  if (features.length > 1) {
    // A large app has dozens of features; the ones that matter here are the
    // most coupled, and the JSON format lists every one.
    const shownFeatures = 10;
    final shown = features.length <= shownFeatures
        ? features
        : ((features.toList()
              ..sort((a, b) =>
                  (b.afferent + b.efferent).compareTo(a.afferent + a.efferent)))
            .take(shownFeatures)
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name)));
    final width = shown.map((f) => f.name.length).reduce(max);
    final untestedIn = countByFeature(graph, untested, depth);
    stdout.writeln('┃  Features at feature_depth $depth — files, imports in '
        'and out, instability, files no test reaches:');
    for (final feature in shown) {
      final instability = feature.instability?.toStringAsFixed(2) ?? '—';
      stdout.writeln('┃     ${feature.name.padRight(width)}  '
          '${'${feature.files}'.padLeft(4)} '
          '${feature.files == 1 ? 'file ' : 'files'}  '
          'in ${'${feature.afferent}'.padLeft(3)}  '
          'out ${'${feature.efferent}'.padLeft(3)}  '
          'I ${instability.padRight(4)}  '
          'untested ${'${untestedIn[feature.name] ?? 0}'.padLeft(3)}');
    }
    if (shown.length < features.length) {
      stdout.writeln('┃     (+${features.length - shown.length} less coupled '
          '— --format=json lists every feature)');
    }

    final pairs = graph.coupling(depth);
    if (pairs.isNotEmpty) {
      stdout.writeln('┃  Strongest coupling:');
      for (final pair in pairs.take(top)) {
        stdout.writeln('┃     ${pair.from} → ${pair.to}  '
            '(${pair.edges} ${pair.edges == 1 ? 'import' : 'imports'})');
      }
      // A cut list read as the whole one hides the pairs past it (#404).
      if (pairs.length > top) {
        stdout.writeln('┃     (+${pairs.length - top} more — --format=json '
            'lists them all)');
      }
    }
  }

  // One folder holding most of lib/ means the depth is one short of the
  // layout: `lib/features/<name>/` is a single feature called `features` at 1.
  final total = features.fold<int>(0, (sum, f) => sum + f.files);
  if (total >= 10 && features.isNotEmpty) {
    final biggest = features.reduce((a, b) => b.files > a.files ? b : a);
    final splits = graph.edges.keys.any((file) =>
        graph.featureOf(file, depth) == biggest.name &&
        graph.featureOf(file, depth + 1) != biggest.name);
    if (biggest.files / total > 0.6 && splits) {
      stdout.writeln('┃  • ${(100 * biggest.files / total).round()}% of the '
          'library sits in ${biggest.name} — feature_depth: ${depth + 1} '
          'splits it');
    }
  }
}

/// The import graph of the [scanned] files, with each file's raw URIs, the
/// files that declare a `main()` and the sub-packages, as directory -> name.
/// Null, once every file it could not read is said, when one could not be
/// read: a graph missing a node is missing every edge that left it.
/// [apps] is what [_subPackages] takes. [declarations], when given, gets what
/// each file declares at its top level, read in the same pass (#296); with
/// [libOnly], only the files under a `lib/` that no generator wrote, the ones
/// `--map` names (#303, #392). [generated], when given, gets the files a
/// generator wrote, `flutter gen-l10n` included.
({
  ImportGraph graph,
  Map<String, List<String>> directives,
  Set<String> mains,
  Map<String, String> packages,
})? _readGraph(
  String currentPath,
  String packageName,
  Map<String, File> scanned,
  List<String> members, {
  bool apps = false,
  Map<String, ({List<Declaration> declarations, bool isPart})>? declarations,
  bool libOnly = false,
  Set<String>? generated,
}) {
  final directives = <String, List<String>>{};
  final mains = <String>{};
  final unreadable = <String>[];
  final packageNames = <String, String?>{};
  final l10nFiles = <String, String?>{};
  for (final entry in scanned.entries) {
    final path = _relative(currentPath, entry.key);
    final List<String> lines;
    try {
      // Directives are ASCII. A Latin-1 comment must not cost the file its
      // place in the graph, so decode leniently instead of failing.
      lines = const LineSplitter().convert(
        utf8.decode(entry.value.readAsBytesSync(), allowMalformed: true),
      );
    } on FileSystemException catch (e) {
      unreadable.add('$path: ${e.osError?.message ?? e.message}');
      continue;
    }
    directives[path] = sort.directiveUris(lines);
    if (sort.declaresMain(lines)) mains.add(path);
    final isGenerated = sort.isGenerated(lines);
    if (generated != null) {
      final file = '$currentPath/$path';
      final owner =
          _owningPackage(currentPath, file, packageName, packageNames);
      if (isGenerated || _fromGenL10n(owner.root, file, l10nFiles)) {
        generated.add(path);
      }
    }
    // A generated file's public names are the generator's plumbing, such as
    // freezed's `XPatterns` (#392).
    if (!libOnly ||
        (path.startsWith('lib/') || path.contains('/lib/')) && !isGenerated) {
      declarations?[path] = topLevelDeclarations(lines);
    }
  }

  if (unreadable.isNotEmpty) {
    for (final failure in unreadable) {
      _error('could not read $failure');
    }
    stderr.writeln('🚨 ${unreadable.length} file(s) could not be read; a graph '
        'with a node missing would report every file it imports as dead.');
    return null;
  }

  final packages = _subPackages(currentPath, scanned.keys, members, apps: apps);
  final graph = ImportGraph.build(directives, packageName, packages: packages);
  return (
    graph: graph,
    directives: directives,
    mains: mains,
    packages: packages,
  );
}

/// The path in [graph] that [arg] names, a path from the project root or a
/// `package:` URI, resolved as `--where` resolves it (#266). It may name
/// nothing the graph holds.
String? _graphPath(
  String currentPath,
  String packageName,
  ImportGraph graph,
  String arg,
) =>
    arg.startsWith('package:')
        ? resolveUri(arg,
            from: '', packageName: packageName, packages: graph.packages)
        : files.projectRelative(currentPath, arg, mustExist: false);

/// `--deps`: for each of [paths], the project files it imports and the files
/// that import it, [depth] steps out (null: to the end), the packages from
/// outside the project those imports reach, the tests that reach it at any
/// depth and the cycle it is in (#136). Each list has the nearest first, and
/// an entry past one step says how far it is and through which file (#402).
/// Reads the graph `--report` reads. Returns the exit code.
int _deps(
  String currentPath,
  String packageName,
  List<String> paths, {
  required List<String> includeFiles,
  required List<String> members,
  required int? depth,
  required int featureDepth,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final read =
      _readGraph(currentPath, packageName, scanned, members, apps: true);
  if (read == null) return 1;
  final (:graph, :directives, mains: _, packages: _) = read;

  final targets = <String>[];
  for (final arg in paths) {
    final path = _graphPath(currentPath, packageName, graph, arg);
    if (path == null || !directives.containsKey(path)) {
      _error('$arg is not a Dart file in the import graph. --deps takes a '
          'path from the project root, such as lib/main.dart, or a package: '
          'URI.');
      return 1;
    }
    targets.add(path);
  }

  final importers = graph.importers;
  // One step alone is by path.
  final near = depth == 1 ? null : featureDepth;
  final ownPackages = graph.packages.values.toSet();
  final testFolders = _testFolders(graph.packages.keys);
  // Each file of a cycle with its group, built once: a search of the groups
  // per file, and of the group per line printed, was quadratic (#260).
  final cycleOf = {
    for (final group in graph.cycles())
      for (final file in group) file: group,
  };

  for (final (index, path) in targets.indexed) {
    // A package is one step past the file that imports it, so at --depth=n
    // only the files fewer than n steps out bring theirs: at 1, the file's own.
    final reached = nearestFirst(
        graph,
        path,
        (file) => [
              ...?graph.edges[file],
              for (final uri in directives[file] ?? const <String>[])
                if (uri.startsWith('package:') &&
                    !ownPackages.contains(
                        uri.substring('package:'.length).split('/').first))
                  uri.split('/').first,
            ],
        steps: depth,
        featureDepth: near);
    final imports = {...reached}
      ..removeWhere((entry, _) => entry.startsWith('package:'));
    final packages = {...reached}
      ..removeWhere((entry, _) => !entry.startsWith('package:'));
    final importedBy = nearestFirst(graph, path, (file) => importers[file],
        steps: depth, featureDepth: near);
    // Only what `dart test` runs: a helper under test/ is not a test.
    final tests = nearestFirst(graph, path, (file) => importers[file],
        featureDepth: featureDepth)
      ..removeWhere((file, _) =>
          !file.endsWith('_test.dart') || !testFolders.any(file.startsWith));
    final cycle = cycleOf[path];
    // A file of a cycle can be nearer one way than the other: the shorter.
    final distance = <String, int>{};
    for (final list in [imports, importedBy, tests]) {
      list.forEach((file, reach) => distance.update(
          file, (other) => min(other, reach.distance),
          ifAbsent: () => reach.distance));
    }

    _add('deps', {
      'path': path,
      'imports': [...imports.keys],
      // Not importedBy and cycle, a count and an index in --report's
      // files[]; a package bare, as --where and --report name it (#262).
      'packages': [
        for (final name in packages.keys) name.substring('package:'.length),
      ],
      'importers': [...importedBy.keys],
      'tests': [...tests.keys],
      'distance': distance,
      'cycleFiles': cycle,
    });

    if (index > 0) stdout.writeln();
    stdout.writeln(path);
    void section(
        String title, Map<String, ({int distance, String via})> entries) {
      stdout.writeln('  $title (${entries.length})');
      final width = entries.keys.fold(0, (w, entry) => max(w, entry.length));
      entries.forEach((entry, reach) {
        final notes = [
          if (cycle != null && identical(cycleOf[entry], cycle)) '↺ cycle',
          if (reach.distance > 1) '(${reach.distance}, via ${reach.via})',
        ];
        stdout.writeln(notes.isEmpty
            ? '    $entry'
            : '    ${entry.padRight(width)}  ${notes.join('  ')}');
      });
    }

    section('imports', {...imports, ...packages});
    section('imported by', importedBy);
    section('tests that reach it', tests);
  }
  return 0;
}

/// `--context`: the files worth reading before editing the one [arg] names,
/// in order, each with its size and why it is listed (#311). First what
/// [importContext] finds in the graph `--deps` reads, then what changed with
/// it in git's history (#401), without the generated files. With [budget],
/// the bytes to spend, a file larger than what is left is listed as cut and
/// a smaller one after it can still enter (#404). A binary file is listed and
/// not counted. Returns the exit code: no history is not an error.
int _context(
  String currentPath,
  String packageName,
  String arg, {
  required List<String> includeFiles,
  required List<String> members,
  required int featureDepth,
  required int? budget,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final generated = <String>{};
  final read = _readGraph(currentPath, packageName, scanned, members,
      apps: true, generated: generated);
  if (read == null) return 1;
  final graph = read.graph;
  final path = _graphPath(currentPath, packageName, graph, arg);
  if (path == null || !graph.edges.containsKey(path)) {
    _error('$arg is not a Dart file in the import graph. --context takes a '
        'path from the project root, such as lib/main.dart, or a package: '
        'URI.');
    return 1;
  }

  final testFolders = _testFolders(graph.packages.keys);
  final near = importContext(graph, path,
      isTest: (file) =>
          file.endsWith('_test.dart') && testFolders.any(file.startsWith),
      featureDepth: featureDepth);
  final (:commits, :skipped, files: changed, :why) =
      _history(currentPath, path);
  final listed = {for (final file in near) file.path};

  final entries = <Map<String, Object?>>[];
  final rows = <(String, int, String)>[];
  var used = 0;
  var cuts = 0;
  void add(String file, String reason, {int? depth, int? together}) {
    if (generated.contains(file) || _toolWritten.hasMatch(file)) return;
    // Through no link, which could lead out of the project: a folder in the
    // history may be one now.
    var at = currentPath;
    for (final segment in file.split('/')) {
      at = '$at/$segment';
      if (FileSystemEntity.isLinkSync(at)) return;
    }
    final int size;
    final bool binary;
    try {
      // What is gone or a submodule is no file to read.
      if (!FileSystemEntity.isFileSync(at)) return;
      size = File(at).lengthSync();
      final head = together == null ? const <int>[] : _head(at);
      // The graph has not read every Dart file the history names.
      if (file.endsWith('.dart') &&
          sort.isGenerated(const LineSplitter()
              .convert(utf8.decode(head, allowMalformed: true)))) {
        return;
      }
      // As git tells.
      binary = head.contains(0);
    } on FileSystemException catch (e) {
      _warn('could not read $file: ${e.osError?.message ?? e.message}');
      return;
    }
    final left = budget == null ? null : budget - used;
    final cut = !binary && left != null && size > left;
    if (cut) cuts++;
    if (!cut && !binary) used += size;
    entries.add({
      'path': file,
      'size': size,
      'reason': reason,
      'depth': depth,
      'together': together,
      'commits': together == null ? null : commits,
      'binary': binary,
      'cut': cut,
    });
    rows.add((
      file,
      size,
      [
        together == null ? reason : '$reason in $together of $commits commits',
        if (depth != null && depth > 1) '$depth steps away',
        if (binary) 'binary',
        if (cut) 'cut: $left bytes left',
      ].join(', '),
    ));
  }

  for (final file in near) {
    add(file.path, file.reason, depth: file.depth);
  }
  final fromImports = entries.length;
  for (final (path: file, :together) in changed) {
    if (!listed.contains(file)) {
      add(file, 'changed with it', together: together);
    }
  }
  final note = why ??
      (entries.length > fromImports
          ? null
          : 'nothing more to list changed with it in $minTogether commits or more '
              'and in $minTogetherPercent% of the $commits that count under this '
              'name');

  _json?['context'] = {
    'path': path,
    'budget': budget,
    'used': used,
    'files': entries,
    'history': {'commits': commits, 'skipped': skipped, 'note': note},
  };

  stdout.writeln('$path → ${_plural(rows.length, 'file')}, $used'
      '${budget == null ? '' : ' of $budget'} bytes'
      '${cuts == 0 ? '' : ', $cuts cut'}');
  final width = rows.fold(0, (w, row) => max(w, row.$1.length));
  final digits = rows.fold(0, (w, row) => max(w, '${row.$2}'.length));
  for (final (file, size, reason) in rows) {
    stdout.writeln(
        '  ${file.padRight(width)}  ${'$size'.padLeft(digits)}  $reason');
  }
  if (note != null) stdout.writeln('  changed with it: none, $note');
  if (skipped > 0) {
    stdout.writeln('  changed with it: skipped ${_plural(skipped, 'commit')} '
        'of more than $bulkFiles files');
  }
  return 0;
}

/// The first 8000 bytes of the file at [path], where git looks for the NUL
/// of a binary file.
List<int> _head(String path) {
  final file = File(path).openSync();
  try {
    return file.readSync(8000);
  } finally {
    file.closeSync();
  }
}

/// What changed with [path] in git's history, as [changedWith] reads it, or
/// [why] there is none: no repository, a shallow clone, whose history is cut
/// where the clone was, or no commit.
({
  int commits,
  int skipped,
  List<({String path, int together})> files,
  String? why,
}) _history(String currentPath, String path) {
  final repository = _runGit(
      currentPath, ['rev-parse', '--is-shallow-repository', '--show-prefix']);
  String? why;
  var log = '';
  var prefix = '';
  if (repository.out case final out?) {
    final lines = const LineSplitter().convert(out);
    if (lines.first == 'true') {
      why = 'this is a shallow clone, with no history to read (in CI, '
          'fetch-depth: 0)';
    } else {
      prefix = lines.length > 1 ? lines[1] : '';
      // One rule whatever the user's git config says: a rename is one file,
      // names start at the top of the repository, and [path] is no pattern.
      final result = _runGit(currentPath, [
        '--literal-pathspecs',
        '-c',
        'diff.relative=false',
        '-c',
        'log.showRoot=true',
        'log',
        '--no-merges',
        '--no-follow',
        '--no-show-signature',
        '--find-renames',
        '--full-diff',
        '--name-only',
        '-z',
        '--format=%x00',
        '-n',
        '$historyCommits',
        '--',
        path,
      ]);
      log = result.out ?? '';
      if (result.out == null) {
        why = 'git gave no history: ${result.said}';
      } else if (log.isEmpty) {
        why = 'no commit touches the file under this name (a move starts its '
            'history again)';
      }
    }
  } else {
    why = 'git gave no history: ${repository.said}';
  }
  final (:commits, :skipped, files: changed) =
      changedWith(log, path, prefix: prefix);
  return (commits: commits, skipped: skipped, files: changed, why: why);
}

/// `--where` (#137): the project file [query] names, and its `package:` URI
/// and package. [query] is a `package:` URI, a path from the project root, or,
/// with [fromArg], a URI written in that file. With [fromArg] the answer has
/// the directive that file needs to reach it, in the form [package] asks for,
/// or, when it is null, the form the project already writes; the text gives
/// it for a path or a `package:` URI. Returns the exit code.
int _where(
  String currentPath,
  String packageName,
  String query,
  String? fromArg, {
  required List<String> includeFiles,
  required List<String> members,
  required bool? package,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final read =
      _readGraph(currentPath, packageName, scanned, members, apps: true);
  if (read == null) return 1;
  final (:graph, :directives, mains: _, :packages) = read;

  final from = fromArg == null ? null : _fromFile(currentPath, fromArg);
  if (fromArg != null && from == null) return 1;

  final asPath = query.startsWith('package:')
      ? null
      : files.projectRelative(currentPath, query, mustExist: false);
  final isPath = asPath != null && directives.containsKey(asPath);
  final path = isPath
      ? asPath
      : query.startsWith('package:') || from != null
          ? resolveUri(query,
              from: from ?? '', packageName: packageName, packages: packages)
          : asPath;
  if (path == null || !directives.containsKey(path)) {
    final name = RegExp(r'^package:([^/]+)/').firstMatch(query)?[1];
    if (name != null && !graph.packages.containsValue(name)) {
      _error('$query is in package:$name, which is not a package of this '
          'project.');
      return 1;
    }
    // The file it most likely meant: fewest edits from what was asked.
    String? closest;
    var best = 0;
    for (final file in directives.keys) {
      final distance = editDistance(file, path ?? query);
      if (closest == null || distance < best) {
        closest = file;
        best = distance;
      }
    }
    _error('$query names no Dart file in the project'
        '${closest == null ? '.' : '. The closest is $closest.'}');
    return 1;
  }

  final (:dir, :name, :uri) = _packageOf(path, graph);

  // --from was ignored for a package: URI (#265).
  String? directive;
  if (from != null) {
    directive = _importLine(from, path,
        directives: directives,
        graph: graph,
        packageName: packageName,
        package: package);
    if (directive == null) {
      _error('$path is outside every lib/, so no import in $from, under '
          'lib/, reaches it: Dart stops a relative path at lib/.');
      return 1;
    }
  }

  _json?['where'] = {
    'path': path,
    'uri': uri,
    'package': name,
    'member': dir.isEmpty ? null : dir,
    'directive': directive,
  };
  final about = '($name${dir.isEmpty ? '' : ', member $dir'})';
  // A URI written in --from asks which file it names, not how to reach it.
  stdout.writeln(switch (directive) {
    final line? when isPath || query.startsWith('package:') => line,
    _ when !isPath => '$path  $about',
    _ => '${uri ?? '$path has no package: URI, being outside lib/'}  $about',
  });
  return 0;
}

/// [fromArg], the file `--from` names, as a path from the project root; null
/// once an error says why it names none: it is outside the project, or a
/// folder.
String? _fromFile(String currentPath, String fromArg) {
  final from = files.projectRelative(currentPath, fromArg, mustExist: false);
  if (from == null) {
    _error('--from takes a file inside the project, and $fromArg is '
        'outside it.');
    return null;
  }
  // Read as a file, a folder's last name stood for a file in the folder
  // above, and the directive was wrong in every file of it (#247).
  if (RegExp(r'[/\\]$').hasMatch(fromArg) ||
      FileSystemEntity.isDirectorySync('$currentPath/$from')) {
    _error('--from takes a file, and $fromArg is a folder. Name the file the '
        'directive goes in; a new one works too '
        '(${from.isEmpty ? '' : '$from/'}new.dart).');
    return null;
  }
  return from;
}

/// The package the project file [path] is in, by its directory in [graph]
/// ('' for the root) and its name, and the `package:` URI of [path], null
/// outside every `lib/`.
({String dir, String name, String? uri}) _packageOf(
    String path, ImportGraph graph) {
  final dir = graph.packages.keys.fold(
    '',
    (found, d) => d.length > found.length && path.startsWith('$d/') ? d : found,
  );
  final name = graph.packages[dir]!;
  final lib = libraryRoot(path, graph.packages);
  return (
    dir: dir,
    name: name,
    uri: lib == null ? null : 'package:$name/${path.substring(lib.length)}',
  );
}

/// The import line [from] needs to reach [path], both project files read
/// into [directives] and [graph]: in the form [package] asks for, or, when it
/// is null, the form the project writes between these two folders, or else
/// between any two files of one `lib/`; relative on a tie, as Effective Dart
/// prefers. That form only decides where both reach the file. Null from a
/// file under `lib/` to one outside every `lib/`, which no URI reaches.
String? _importLine(
  String from,
  String path, {
  required Map<String, List<String>> directives,
  required ImportGraph graph,
  required String packageName,
  required bool? package,
}) {
  String folder(String file) => file.substring(0, file.lastIndexOf('/') + 1);
  int lean(bool Function(String file, String target) counts) {
    var lean = 0;
    for (final MapEntry(key: file, value: uris) in directives.entries) {
      final own = libraryRoot(file, graph.packages);
      for (final written in uris) {
        final target = resolveUri(written,
            from: file, packageName: packageName, packages: graph.packages);
        if (own == null ||
            target == null ||
            libraryRoot(target, graph.packages) != own ||
            !counts(file, target)) {
          continue;
        }
        lean += written.startsWith('package:') ? 1 : -1;
      }
    }
    return lean;
  }

  final here = lean((file, target) =>
      folder(file) == folder(from) && folder(target) == folder(path));
  final written = sort.importUri(from, path,
      packageName: packageName,
      packages: graph.packages,
      package: package ?? (here != 0 ? here : lean((_, __) => true)) > 0);
  return written == null ? null : "import '$written';";
}

/// `--find` (#296): the project files that declare each of [names] at their
/// top level, a part's names under the library that owns it, which is the
/// file to import. Each with its kind, line and `package:` URI, the project
/// files that export it (its barrels), and with [fromArg] the import line
/// that file needs, as `--where --from` gives it, in the form [package] asks
/// for. A name under the `lib/src/` of another package is imported from a
/// public library of it, or has no line when none exports it (#432). Every
/// match when there are several. Returns the exit code: 1 when a name is
/// declared nowhere.
///
/// After the project's, the answers are the SDK's `dart:` libraries and then
/// the packages the package config lists, the pubspec's first, each by the
/// public library that reaches the name (#313). Each entry says where it
/// comes from in `source`: `project`, `sdk`, `dependency` or `transitive`.
int _find(
  String currentPath,
  String packageName,
  List<String> names,
  String? fromArg, {
  required List<String> includeFiles,
  required List<String> members,
  required bool? package,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final declared = <String, ({List<Declaration> declarations, bool isPart})>{};
  final read = _readGraph(currentPath, packageName, scanned, members,
      apps: true, declarations: declared);
  if (read == null) return 1;
  final (:graph, :directives, mains: _, packages: _) = read;

  final fromFile = fromArg == null ? null : _fromFile(currentPath, fromArg);
  if (fromArg != null && fromFile == null) return 1;

  final importers = graph.importers;
  String library(String part) => _libraryOf(part, declared, importers);

  // A part cannot hold an import: it goes in the library the part is of.
  final from = fromFile == null ? null : library(fromFile);
  if (from != fromFile) {
    _warn('$fromFile is a part, which cannot hold imports: the import lines '
        'are for $from, its library.');
  }

  // The SDK and the packages are read for the first name that asks, and
  // once, so a run that names only private names reads none.
  final _Outside? outside = names.any((name) => !name.startsWith('_'))
      ? _dependencyIndex(currentPath, graph.packages,
          owner: from == null
              ? null
              : _owningPackage(
                  currentPath, '$currentPath/$from', packageName, {}).root)
      : null;

  var code = 0;
  var printed = 0;
  for (final name in {...names}) {
    final found = [
      for (final MapEntry(key: file, value: (:declarations, isPart: _))
          in declared.entries)
        for (final declaration in declarations)
          if (declaration.name == name) (file, declaration),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final hits = name.startsWith('_') ? const <_Hit>[] : outside!.lookup(name);
    if (found.isEmpty && hits.isEmpty) {
      _error(name.startsWith('_')
          ? '$name is private, and --find reads public names only.'
          : 'no project file, dart: library or dependency declares $name at '
              'its top level.');
      code = 1;
      continue;
    }
    for (final (file, declaration) in found) {
      final path = library(file);
      final at = _packageOf(path, graph);
      // shortcut: direct exporters only; follow export chains if a barrel of
      // barrels is asked for.
      final exportedBy =
          _exporters(currentPath, packageName, graph, importers, path, name);
      // A part that no library parts is no library: no import reaches it.
      final orphan = declared[path]?.isPart ?? false;
      final target = from == null || from == path || orphan
          ? null
          : _importTarget(currentPath, packageName, from, path, name,
                  graph: graph, importers: importers, declared: declared)
              .target;
      final directive = target == null
          ? null
          : _importLine(from!, target,
              directives: directives,
              graph: graph,
              packageName: packageName,
              package: package);
      _add('find', {
        'name': name,
        'kind': declaration.kind,
        'path': path,
        'declaredIn': file,
        'line': declaration.line,
        'uri': at.uri,
        'package': at.name,
        'member': at.dir.isEmpty ? null : at.dir,
        'exportedBy': exportedBy,
        'directive': directive,
        'source': 'project',
      });

      if (printed++ > 0) stdout.writeln();
      stdout.writeln('$name  ${declaration.kind}  $file:${declaration.line}');
      if (file != path) stdout.writeln('  part of $path');
      if (at.uri != null) stdout.writeln('  ${at.uri}');
      for (final barrel in exportedBy) {
        stdout.writeln('  exported by $barrel');
      }
      if (from == null) continue;
      stdout.writeln(switch (directive) {
        final line? => '  import for $from:\n    $line',
        _ when from == path => '  $from declares it: no import needed',
        _ when orphan => '  no import reaches it: $path is a part that no '
            'library parts',
        _ when target == null => '  no import reaches it: no public library '
            'of ${at.name} exports $name',
        _ => '  no import in $from, under lib/, reaches it: Dart stops a '
            'relative path at lib/',
      });
    }

    // The SDK's, then the dependencies', by their public URI: the line to
    // paste, never a file under src/.
    for (final hit in hits) {
      final directive = from == null ? null : "import '${hit.uri}';";
      _add('find', {
        'name': name,
        'kind': hit.declaration.kind,
        'path': hit.path,
        'declaredIn': hit.declaredIn,
        'line': hit.declaration.line,
        'uri': hit.uri,
        'package': hit.package,
        'member': null,
        'exportedBy': hit.exportedBy,
        'directive': directive,
        'source': hit.source,
      });

      if (printed++ > 0) stdout.writeln();
      stdout.writeln('$name  ${hit.declaration.kind}  ${hit.uri}');
      stdout.writeln('  declared in ${hit.declaredIn}:${hit.declaration.line}');
      for (final other in hit.exportedBy) {
        stdout.writeln('  also through $other');
      }
      if (hit.source == 'transitive') stdout.writeln('  not in your pubspec');
      if (directive != null) {
        stdout.writeln('  import for $from:\n    $directive');
      }
    }
  }
  return code;
}

/// The project files that `export` [file] and let [name] through, sorted. Only
/// the files that point at it in [importers] are read again, not the project.
List<String> _exporters(
  String currentPath,
  String packageName,
  ImportGraph graph,
  Map<String, Set<String>> importers,
  String file,
  String name,
) =>
    [
      for (final other in [...?importers[file]]..sort())
        if (_lines(currentPath, other) case final lines?
            when sort.exportUris(lines, name).any((uri) =>
                resolveUri(uri,
                    from: other,
                    packageName: packageName,
                    packages: graph.packages) ==
                file))
          other,
    ];

/// The file an import in [from] should name to get [name], which the library
/// [path] declares: [path] itself, unless it is under the `lib/src/` of
/// another package, private to it (#432). Then it is the public library of
/// that package [pickLibrary] picks from [through], the ones that reach the
/// name down any chain of exports, or null when there is none.
({String? target, List<String> through}) _importTarget(
  String currentPath,
  String packageName,
  String from,
  String path,
  String name, {
  required ImportGraph graph,
  required Map<String, Set<String>> importers,
  required Map<String, ({List<Declaration> declarations, bool isPart})>
      declared,
}) {
  final home = _packageOf(path, graph);
  final private = home.uri?.startsWith('package:${home.name}/src/') ?? false;
  if (!private || _packageOf(from, graph).dir == home.dir) {
    return (target: path, through: const []);
  }
  // A library that declares the name passes on its own, not this one.
  final seen = {path, ..._declaringLibraries(name, declared, importers)};
  final queue = [path];
  final public = <String, String>{};
  for (var i = 0; i < queue.length; i++) {
    for (final file in _exporters(
        currentPath, packageName, graph, importers, queue[i], name)) {
      if (!seen.add(file)) continue;
      queue.add(file);
      final (:dir, name: _, :uri) = _packageOf(file, graph);
      if (dir == home.dir && uri != null && !uri.contains('/src/')) {
        public[uri] = file;
      }
    }
  }
  return (
    target: public.isEmpty
        ? null
        : public[pickLibrary(home.name, [...public.keys])],
    through: [...public.values],
  );
}

/// The name in [query], which `--uses` and `--extract` take as `<Name>` or
/// `<path>:<Name>` (#403), or null once an error says what is wrong with it.
String? _askedName(String query, {required String flag}) {
  final colon = query.lastIndexOf(':');
  final name = query.substring(colon + 1);
  if (colon == 0 || !RegExp(r'^[A-Za-z_$][\w$]*$').hasMatch(name)) {
    _error('$flag takes a top-level name, $flag UserRepository, or the file '
        'that declares it too, $flag lib/core/user.dart:User, and got '
        '"$query".');
    return null;
  }
  if (name.startsWith('_')) {
    _error('$name is private, and $flag reads public names only.');
    return null;
  }
  return name;
}

/// The one rule for a mode that acts on a name (#403): the file that declares
/// [name], and its declaration there, when one library of the project does, or
/// the one [query] picks as `<path>:<Name>`. Null once an error says why there
/// is none: no project file declares it, or several do, which are listed and
/// go into the document's `candidates`. It never guesses. [then] is what
/// follows the name on the command line of [flag].
(String, Declaration)? _oneLibrary(
  String currentPath,
  String packageName,
  String query,
  String name, {
  required ImportGraph graph,
  required Map<String, ({List<Declaration> declarations, bool isPart})>
      declared,
  required int featureDepth,
  required String flag,
  String then = '',
}) {
  final importers = graph.importers;
  String library(String file) => _libraryOf(file, declared, importers);

  final all = [
    for (final MapEntry(key: file, value: (:declarations, isPart: _))
        in declared.entries)
      for (final declaration in declarations)
        if (declaration.name == name) (file, declaration),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var found = all;
  final colon = query.lastIndexOf(':');
  if (colon > 0) {
    final arg = query.substring(0, colon);
    final path = _graphPath(currentPath, packageName, graph, arg);
    if (path == null || !declared.containsKey(path)) {
      _error('$arg is not a Dart file in the import graph. $flag takes a '
          'path from the project root, such as lib/core/user.dart:$name, or a '
          'package: URI.');
      return null;
    }
    found = [
      for (final hit in all)
        if (hit.$1 == path || library(hit.$1) == path) hit,
    ];
    if (found.isEmpty) {
      _error('$path does not declare $name at its top level.');
      return null;
    }
  }
  if (found.isEmpty) {
    final hits = _dependencyIndex(currentPath, graph.packages).lookup(name);
    _error('no project file declares $name at its top level'
        '${hits.isEmpty ? '.' : ': it comes from '
            '${hits.map((hit) => hit.uri).join(', ')}, and $flag reads the '
            'names of the project only.'}');
    return null;
  }
  // By library: a getter and its setter in a part of its file are one name.
  if ({for (final (file, _) in found) library(file)}.length > 1) {
    _json?['ambiguous'] = true;
    _error('${found.length} project files declare $name. Pick one: $flag '
        '${found.first.$1}:$name$then');
    for (final (file, declaration) in found) {
      _add('candidates', {
        'path': file,
        'line': declaration.line,
        'kind': declaration.kind,
      });
      final feature = graph.featureOf(file, featureDepth);
      stderr.writeln('  $file:${declaration.line}  ${declaration.kind}'
          '${feature == null ? '' : '  in $feature'}');
    }
    return null;
  }
  return found.first;
}

/// `--uses` (#309): the files that mention the top-level name [query] and get
/// it from the project file that declares it, through an import, straight or
/// by the exports of a barrel, each with the lines that do, and the tests that
/// reach those files. [query] is the name, or `<path>:<Name>` to pick one of
/// the files that declare it. Several with none picked, or none, is refused:
/// no list is given for a name that was guessed. Returns the exit code; a name
/// no other file mentions is an answer, 0.
///
/// The other files of the declaring library, its parts, see the name with no
/// import, so they count too. A part is read with its library's imports.
int _uses(
  String currentPath,
  String packageName,
  String query, {
  required List<String> includeFiles,
  required List<String> members,
  required int featureDepth,
}) {
  final name = _askedName(query, flag: '--uses');
  if (name == null) return 1;
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final declared = <String, ({List<Declaration> declarations, bool isPart})>{};
  final read = _readGraph(currentPath, packageName, scanned, members,
      apps: true, declarations: declared);
  if (read == null) return 1;
  final (:graph, :directives, mains: _, packages: _) = read;
  final importers = graph.importers;
  String library(String file) => _libraryOf(file, declared, importers);

  final found = _oneLibrary(currentPath, packageName, query, name,
      graph: graph,
      declared: declared,
      featureDepth: featureDepth,
      flag: '--uses');
  if (found == null) return 1;
  final (file, declaration) = found;
  final path = library(file);
  if (declaration.kind == 'extension') {
    _warn('$name is an extension: a file that only calls its members does not '
        'name it, so it is not listed. --deps $path gives every importer.');
  }
  // A library that declares the name means its own, whatever it imports, and
  // passes on no other.
  final declaring = _declaringLibraries(name, declared, importers);
  bool gives(String from, List<String> uris, String target) => uris.any((uri) =>
      resolveUri(uri,
          from: from, packageName: packageName, packages: graph.packages) ==
      target);

  // The libraries an import gets the name from: the one that declares it, and
  // the barrels that pass it on, a barrel of barrels too.
  final givers = {path};
  final queue = [path];
  // Each library that gets the name: by which prefixes (null for none), and
  // the lines of its directives that name it.
  final getting = <String, ({Set<String?> prefixes, Set<int> lines})>{
    path: (prefixes: {null}, lines: {}),
  };
  for (var i = 0; i < queue.length; i++) {
    for (final other in importers[queue[i]] ?? const <String>{}) {
      final lines = _lines(currentPath, other);
      if (lines == null || other == path) continue;
      for (final directive in sort.directivesGiving(lines, name)) {
        if (!gives(other, directive.uris, queue[i])) continue;
        final how = getting[other] ??= (prefixes: <String?>{}, lines: <int>{});
        how.lines.addAll(directive.lines);
        if (directive.isExport) {
          if (!declaring.contains(other) && givers.add(other)) queue.add(other);
        } else if (directive.prefix != null || !declaring.contains(other)) {
          how.prefixes.add(directive.prefix);
        }
      }
    }
  }

  final users = <String, List<({int line, String text})>>{};
  for (final other in declared.keys.toList()..sort()) {
    final how = getting[library(other)];
    if (how == null || other == file) continue;
    final lines = _lines(currentPath, other) ?? const [];
    final at = {
      if (library(other) == other) ...how.lines,
      ...sort.mentions(lines, name, how.prefixes),
    }.toList()
      ..sort();
    if (at.isEmpty) continue;
    users[other] = [
      for (final line in at) (line: line, text: lines[line - 1].trim()),
    ];
  }
  // As --deps lists them, and a test that uses the name itself.
  final testFolders = _testFolders(graph.packages.keys);
  final tests = _toward(importers, [...users.keys])
      .keys
      .where((file) =>
          file.endsWith('_test.dart') && testFolders.any(file.startsWith))
      .toList()
    ..sort();

  _json?['uses'] = {
    'name': name,
    'kind': declaration.kind,
    'path': path,
    'declaredIn': file,
    'line': declaration.line,
    'files': [
      for (final MapEntry(key: path, value: lines) in users.entries)
        {
          'path': path,
          'lines': [
            for (final (:line, :text) in lines) {'line': line, 'text': text},
          ],
        },
    ],
    'tests': tests,
  };
  stdout.writeln('$name  ${declaration.kind}  $file:${declaration.line}');
  if (file != path) stdout.writeln('  part of $path');
  stdout.writeln('  files that mention it (${users.length})');
  users.forEach((path, lines) {
    stdout.writeln('    $path');
    for (final (:line, :text) in lines) {
      stdout.writeln('      $line: $text');
    }
  });
  stdout.writeln('  tests that reach them (${tests.length})');
  for (final test in tests) {
    stdout.writeln('    $test');
  }
  return 0;
}

/// The library [part] belongs to: the file that parts it, up a chain of parts
/// too, or [part] itself when it is none. Only a `part` points at a part
/// file, since importing or exporting one does not compile, so the files that
/// point at it in [importers] part it.
String _libraryOf(
  String part,
  Map<String, ({List<Declaration> declarations, bool isPart})> declared,
  Map<String, Set<String>> importers,
) {
  var file = part;
  final seen = {file};
  while (declared[file]?.isPart ?? false) {
    final owners = [...?importers[file]]..sort();
    if (owners.isEmpty || !seen.add(owners.first)) break;
    file = owners.first;
  }
  return file;
}

/// The libraries that declare [name] at their top level, in a part too.
Set<String> _declaringLibraries(
  String name,
  Map<String, ({List<Declaration> declarations, bool isPart})> declared,
  Map<String, Set<String>> importers,
) =>
    {
      for (final MapEntry(key: file, value: (:declarations, isPart: _))
          in declared.entries)
        if (declarations.any((d) => d.name == name))
          _libraryOf(file, declared, importers),
    };

/// `--add-missing` (#297): the import lines to add to each of the run's
/// [runFiles], by its key. One for each name `dart analyze` reports as
/// undefined there that exactly one project file declares, its library
/// imported in the form [package] asks for, as `--find --from` gives it. Each
/// name is said and put in the document's `added`, or in `notAdded` with the
/// reason and the candidates: no guess is written. Under [narrowed] the
/// analyzer reads only [runFiles], else the whole project. Null once an error
/// says why the analyzer gave no answer.
///
/// A name no project file declares is looked for where `--find` looks (#313):
/// exactly one `dart:` library, or else exactly one package the pubspec
/// of the file's own package lists, gives its public import. Not added: one
/// only a transitive package declares, or only a dev dependency where
/// `--report` would flag the import.
Map<String, List<String>>? _missingImports(
  String currentPath,
  String packageName,
  Map<String, File> runFiles, {
  required bool narrowed,
  required List<String> includeFiles,
  required List<String> members,
  required bool? package,
}) {
  if (runFiles.isEmpty) return {};
  // shortcut: a path the analyzer spells another way (a symlink, the case of
  // a drive letter) matches no run file; compare resolved paths if one does.
  final keys = {for (final key in runFiles.keys) files.toPosix(key): key};
  String? keyOf(String file) => keys[files.toPosix(File(file).absolute.path)];
  final args = [
    'analyze',
    '--suppress-analytics', // here as for `dart fix` (#447)
    '--format=json',
    // shortcut: every file on the command line; analyze the folders instead
    // if a long pattern run passes what the system takes.
    if (narrowed)
      for (final key in runFiles.keys) _relative(currentPath, key),
  ];
  stdout.writeln('┏━━ Finding missing imports (dart analyze --format=json)');

  // The tests hand in a recorded report: they never run the analyzer.
  final recorded = Platform.environment['TIDY_IMPORTS_ANALYZE_REPORT'];
  final ProcessResult result;
  try {
    result = recorded != null
        ? ProcessResult(0, 0, File(recorded).readAsStringSync(), '')
        : Process.runSync(_dartExecutable(), args,
            workingDirectory: currentPath,
            stdoutEncoding: utf8,
            stderrEncoding: utf8);
  } on ProcessException catch (e) {
    _error('could not run `dart analyze`: ${e.message}');
    stderr.writeln('--add-missing needs the Dart SDK on PATH.');
    return null;
  } on FileSystemException catch (e) {
    _error('could not read $recorded: ${e.osError?.message ?? e.message}');
    return null;
  }
  final List<UndefinedName> undefined;
  try {
    // Only the run's files: the analyzer reads the whole project unnarrowed.
    undefined = undefinedNames('${result.stdout}', (file) {
      final key = keyOf(file);
      return key == null
          ? null
          : _lines(currentPath, _relative(currentPath, key));
    });
  } on FormatException {
    stderr.writeln('${result.stderr}'.trim());
    _error('`dart analyze` gave no report (exit ${result.exitCode}). It '
        'needs a project that resolves: try `dart pub get` first.');
    return null;
  }

  // The project's declarations, read as --find reads them.
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return null;
  }
  final declared = <String, ({List<Declaration> declarations, bool isPart})>{};
  final read = _readGraph(currentPath, packageName, scanned, members,
      apps: true, declarations: declared);
  if (read == null) return null;
  final (:graph, :directives, mains: _, packages: _) = read;
  final importers = graph.importers;

  // What the SDK and the packages declare, read once and only for a name the
  // project does not declare (#313).
  _Outside? outside;
  final ownerNames = <String, String?>{};
  final pubspecs = <String, YamlMap>{};

  final imports = <String, List<String>>{};
  var added = 0;
  var notAdded = 0;
  for (final (:file, :name, :line) in undefined) {
    final key = keyOf(file)!;
    final path = _relative(currentPath, key);
    final source = _lines(currentPath, path) ?? const [];
    final isPart = declared[path]?.isPart ?? false;
    final generated = sort.isGenerated(source);
    final declaring = _declaringLibraries(name, declared, importers).toList()
      ..sort();
    // The first layer with a declarer decides: the project's files, then the
    // `dart:` libraries, then the packages the pubspec of the file's own
    // package lists. A name only a transitive package declares is never added,
    // since the pubspec would not say where it comes from.
    final hits =
        declaring.isNotEmpty || isPart || generated || name.startsWith('_')
            ? const <_Hit>[]
            : (outside ??= _dependencyIndex(currentPath, graph.packages))
                .lookup(name);
    final owner = _owningPackage(
            currentPath, '$currentPath/$path', packageName, ownerNames)
        .root;
    final pubspec = pubspecs[owner] ??= _pubspecIn(owner);
    final listed = _declaredDependencies(pubspec);
    // As --report says it, so the import added is not its next finding.
    bool isDevOnly(_Hit hit) => auditDependencies(pubspec, directivesByFile: {
          if (File('$owner/lib/main.dart').existsSync()) 'lib/main.dart': [],
          _relative(owner, '$currentPath/$path'): [hit.uri],
        }).devOnly.isNotEmpty;
    final sdk = <_Hit>[];
    final direct = <_Hit>[];
    final devOnly = <_Hit>[];
    final transitive = <_Hit>[];
    for (final hit in hits) {
      (hit.package == null
              ? sdk
              : !listed.contains(hit.package)
                  ? transitive
                  : (isDevOnly(hit) ? devOnly : direct))
          .add(hit);
    }
    final decided = sdk.isNotEmpty ? sdk : direct;

    // The file to import for each declarer, a public library of another
    // package (#432).
    final routes = {
      for (final d in declaring)
        d: _importTarget(currentPath, packageName, path, d, name,
            graph: graph, importers: importers, declared: declared),
    };

    // An export puts no name in scope: only an import counts (#388).
    final uris = sort.importUris(source);
    final imported = decided.isNotEmpty
        ? [
            for (final hit in decided)
              for (final uri in [hit.uri, ...hit.exportedBy])
                if (uris.contains(uri)) uri,
          ]
        : [
            for (final MapEntry(key: d, value: (target: _, :through))
                in routes.entries)
              for (final way in [d, ...through])
                if (uris.any((uri) =>
                    resolveUri(uri,
                        from: path,
                        packageName: packageName,
                        packages: graph.packages) ==
                    way))
                  way,
          ];
    // What the layer that decides names: a file, a `dart:` library or a package
    // library, written as the pubspec reaches it.
    final candidates =
        decided.isNotEmpty ? [for (final hit in decided) hit.uri] : declaring;
    final only = candidates.length == 1 ? candidates.single : null;
    final target = decided.isNotEmpty ? only : routes[only]?.target;
    final directive = target == null || target == path
        ? null
        : decided.isNotEmpty
            ? "import '$target';"
            : _importLine(path, target,
                directives: directives,
                graph: graph,
                packageName: packageName,
                package: package);
    final noun = decided.isEmpty
        ? 'project files'
        : (decided.first.source == 'sdk' ? 'dart: libraries' : 'packages');
    final reason = switch (candidates.length) {
      _ when isPart =>
        'it is a part, which cannot hold imports: add it to its library',
      _ when generated => 'it is generated: its generator writes its imports',
      _ when declaring.contains(path) =>
        'it declares $name itself, so no import is missing',
      _ when imported.isNotEmpty =>
        'it imports ${imported.first} already: a show, a hide or a prefix '
            'keeps $name out',
      0 when devOnly.isNotEmpty =>
        '$name is in ${devOnly.map((hit) => hit.package).join(', ')}, only in '
            'your dev_dependencies: move ${devOnly.length == 1 ? 'it' : 'one'} '
            'to the dependencies to import it here',
      0 when transitive.isNotEmpty =>
        '$name is in ${transitive.map((hit) => hit.package).join(', ')}, '
            'which ${transitive.length == 1 ? 'is' : 'are'} not in your '
            'pubspec: add ${transitive.length == 1 ? 'it' : 'one'} to the '
            'dependencies to import it',
      0 => 'no project file, dart: library or dependency declares $name at '
          'its top level: it may be an extension member or a typo',
      1 when decided.isNotEmpty => null,
      1 when declared[only]?.isPart ?? false =>
        'no import reaches $only: it is a part that no library parts',
      1 when target == null =>
        'no public library of ${_packageOf(only!, graph).name} exports $name: '
            '$only is private to that package',
      1 when directive == null =>
        'no import under lib/ reaches $target: Dart stops a relative path at '
            'lib/',
      1 => null,
      final n => '$n $noun declare $name: import the one you mean',
    };
    if (reason == null) {
      added++;
      final lines = imports[key] ??= [];
      if (!lines.contains(directive)) lines.add(directive!);
      stdout.writeln('┃  $path:$line  $name  $directive');
      _add('added', {
        'path': path,
        'line': line,
        'name': name,
        'target': target,
        'directive': directive,
      });
    } else {
      notAdded++;
      stdout.writeln('┃  $path:$line  $name  not added: $reason');
      _add('notAdded', {
        'path': path,
        'line': line,
        'name': name,
        'reason': reason,
        'candidates': decided.isEmpty && declaring.isEmpty
            ? [
                for (final hit in devOnly.isEmpty ? transitive : devOnly)
                  hit.package
              ]
            : candidates,
      });
    }
  }
  stdout.writeln(undefined.isEmpty
      ? '┗━━ No name is missing an import'
      : '┗━━ $added to add, $notAdded not added');
  return imports;
}

/// The lines of the project file [path], decoded as [_readGraph] decodes
/// them, or null when it cannot be read.
List<String>? _lines(String currentPath, String path) {
  try {
    return const LineSplitter().convert(utf8.decode(
        File('$currentPath/$path').readAsBytesSync(),
        allowMalformed: true));
  } on FileSystemException {
    return null;
  }
}

/// `--suggest-rules` (#310): the `forbidden_imports` rules the import graph
/// already keeps, each with what it rests on, and the YAML that adds them;
/// with [apply], written into the config as --doctor --apply writes its keys.
/// Suggests between the layers of [layerNames], and with [features] between
/// the features at [depth] too.
int _suggestRules(
  String currentPath,
  String packageName, {
  required List<String> includeFiles,
  required List<String> members,
  required List<ForbiddenImport> existing,
  required int depth,
  required bool features,
  required bool apply,
  required bool readOnly,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final read = _readGraph(currentPath, packageName, scanned, members);
  if (read == null) return 1;
  final suggested = suggestRules(read.graph,
      existing: existing, depth: depth, features: features);

  _json?['rules'] = [
    for (final s in suggested)
      {
        'from': s.rule.from,
        'to': s.rule.to,
        'kind': s.kind,
        'fromFiles': s.fromFiles,
        'toFiles': s.toFiles,
      },
  ];
  stdout.writeln('┏━━ Reading the import graph for the boundaries it keeps');
  for (final s in suggested) {
    stdout
      ..writeln('┃  ${s.rule.from} → ${s.rule.to}')
      ..writeln('┃     0 imports from ${_plural(s.fromFiles, 'file')} in '
          '${s.rule.from} to ${_plural(s.toFiles, 'file')} in ${s.rule.to}');
  }
  if (suggested.isEmpty) {
    stdout.writeln('┗━━ ${'✔'.green()} No rule to suggest: no two '
        '${features ? 'layers or features' : 'layers'} with $minRuleFiles '
        'files under lib/ each and no import from one to the other, that the '
        'config does not forbid already. Layers are the folders named '
        '${layerNames.join(', ')}.');
    return 0;
  }
  stdout.writeln('┗━━ • ${_plural(suggested.length, 'rule')} the project '
      'already keeps');

  final rules = [for (final s in suggested) s.rule];
  final (:target, :name, :standalone) = _configFile(currentPath);
  // The entries alone, as the editor writes them into an empty config.
  final snippet = addForbiddenImports('', rules, standalone: standalone)!;
  if (!apply) {
    final where = standalone ? name : 'the tidy_imports: block of $name';
    stdout.writeln('\nAdd to $where — or run again with --apply:\n');
    stdout.writeln(snippet);
    return 0;
  }
  _editConfig(
    target,
    name,
    what: _plural(rules.length, 'forbidden_imports rule'),
    snippet: snippet,
    edit: (text) => addForbiddenImports(text, rules, standalone: standalone),
    // The options as they were, with the rules at the end of the list.
    says: (original, edited) {
      final before = _options(original, standalone: standalone);
      final list = before?['forbidden_imports'];
      final expected = {
        ...?before,
        'forbidden_imports': [
          if (list is List) ...list,
          for (final rule in rules) {'from': rule.from, 'to': rule.to},
        ],
      };
      try {
        return jsonEncode(expected) ==
            jsonEncode(_options(edited, standalone: standalone));
      } on JsonUnsupportedObjectError {
        return false; // A key that is not a string: paste, never guess.
      }
    },
    readOnly: readOnly,
  );
  return 0;
}

/// `--place` (#302): the folder for a new file named [nameArg], from where
/// the project keeps the files that share its suffix, the last `_word` of the
/// name. Their folders are grouped with each one's feature at [depth] written
/// `*`, so `lib/features/*/data/` is the `data/` of every feature; a group in
/// one feature keeps its real folder. The largest group is the answer when it
/// holds 3 of those files or more and two in every three; with [featureArg],
/// the full path in that feature. No file is read, only their paths. Returns
/// the exit code: 1, with the groups, when no group is that clear, since a
/// guess would put the file in the wrong place with the tool's authority.
int _place(
  String currentPath,
  String packageName,
  String nameArg,
  String? featureArg, {
  required List<String> includeFiles,
  required List<String> members,
  required int depth,
}) {
  final name = nameArg.split(RegExp(r'[/\\]')).last;
  final stem = name.endsWith('.dart') ? name.substring(0, name.length - 5) : '';
  final cut = stem.lastIndexOf('_');
  if (cut < 0 || cut == stem.length - 1) {
    _error('--place takes the name of a Dart file with a suffix, the last '
        '_word of the name: --place cart_repository.dart.');
    return 1;
  }
  final suffix = stem.substring(cut);
  final pattern = '*$suffix.dart';

  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  // The packages are all featureOf needs: it cuts a path at its lib/.
  final graph = ImportGraph(const {}, packages: {
    '': packageName,
    ..._subPackages(currentPath, scanned.keys, members, apps: true),
  });
  // A fake or a page object under test/ is no place for the real file.
  final testFolders =
      suffix == '_test' ? const <String>[] : _testFolders(graph.packages.keys);
  final paths = [
    for (final path in scanned.keys)
      if (_relative(currentPath, path) case final file
          when file.endsWith('$suffix.dart') &&
              !testFolders.any(file.startsWith))
        file,
  ];

  // The groups at [depth], the largest first.
  List<({String folder, int files})> rank(int depth) {
    final groups = <String, List<String>>{};
    for (final file in paths) {
      final folder = file.substring(0, file.lastIndexOf('/') + 1);
      final feature = graph.featureOf(file, depth);
      // Null outside every lib/, and the lib/ itself for a file in no feature.
      final key = feature == null || feature == graph.featureOf(file, 0)
          ? folder
          : '${feature.substring(0, feature.lastIndexOf('/'))}/*'
              '${folder.substring(feature.length)}';
      (groups[key] ??= []).add(folder);
    }
    return [
      for (final MapEntry(key: key, value: folders) in groups.entries)
        (
          folder: folders.toSet().length == 1 ? folders.first : key,
          files: folders.length,
        ),
    ]..sort((a, b) => a.files != b.files
        ? b.files.compareTo(a.files)
        : a.folder.compareTo(b.folder));
  }

  bool clear(List<({String folder, int files})> ranked) =>
      ranked.isNotEmpty &&
      ranked.first.files >= 3 &&
      ranked.first.files * 3 >= paths.length * 2;

  final ranked = rank(depth);
  final top = clear(ranked) ? ranked.first : null;
  String? path;
  if (top != null) {
    final star = top.folder.indexOf('/*/');
    if (star < 0) {
      path = '${top.folder}$name';
      if (featureArg != null) {
        _warn('the $pattern files are in one folder, not one per feature, so '
            '--feature does not change where $name goes.');
      }
    } else if (featureArg != null) {
      final parent = top.folder.substring(0, star + 1);
      final feature =
          files.projectRelative(currentPath, featureArg, mustExist: false);
      if (feature == null ||
          !feature.startsWith(parent) ||
          feature.length == parent.length ||
          feature.substring(parent.length).contains('/')) {
        _error('--feature takes a folder in $parent, where each feature '
            'keeps its $pattern files, and $featureArg is not one.');
        return 1;
      }
      path = '$feature${top.folder.substring(star + 2)}$name';
    }
  }

  _json?['place'] = {
    'name': name,
    'suffix': suffix,
    'files': paths.length,
    'folder': top?.folder,
    'path': path,
    'folders': [
      for (final group in ranked)
        {'folder': group.folder, 'files': group.files},
    ],
  };
  if (top != null) {
    stdout
      ..writeln(path ?? top.folder)
      ..writeln('  ${top.files} of ${paths.length} $pattern files are in '
          '${top.folder}');
    return 0;
  }
  if (paths.isEmpty) {
    _error('no project file is named $pattern, so the layout suggests no '
        'folder for $name.');
    return 1;
  }
  final among = [
    for (final group in ranked.take(3)) '${group.files} in ${group.folder}',
    if (ranked.length > 3) '…',
  ].join(', ');
  // `lib/features/<name>/` at depth 1 is one feature: say the depth that
  // finds the pattern, as --report says the depth that splits it.
  final deeper = rank(depth + 1);
  final hint = clear(deeper)
      ? ' At --feature-depth=${depth + 1}, ${deeper.first.files} of '
          '${paths.length} are in ${deeper.first.folder}.'
      : '';
  _error('no clear folder for $pattern: $among. --place names one that '
      'holds 3 of them or more and two in every three.$hint');
  return 1;
}

/// The lines around the block `--map --write` owns in a file (#138).
const _mapStart = '<!-- tidy_imports:map -->';
const _mapEnd = '<!-- /tidy_imports:map -->';

/// `--map`: a short Markdown outline of the project, for a person or an agent
/// starting on it (#138): its packages, entry points, features, most imported
/// files, `forbidden_imports` rules and the count of `--report`'s findings.
/// Read from the graph `--report` reads, so the counts agree with it. Under
/// each feature, its note from [featureNotes] and its main public names
/// (#301). Printed, or put between the markers of [writeTo], which [check]
/// only compares. A note for a feature the map does not show goes to
/// [sayIssues]. Returns the exit code.
int _map(
  String currentPath,
  String packageName,
  YamlMap pubspec, {
  required List<String> includeFiles,
  required List<String> members,
  required List<RegExp> ignoreMatchers,
  required List<String> reportRoots,
  required List<ForbiddenImport> forbiddenImports,
  required int featureDepth,
  required Map<String, String> featureNotes,
  required void Function(List<String> issues) sayIssues,
  required String? writeTo,
  required bool check,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final declared = <String, ({List<Declaration> declarations, bool isPart})>{};
  final generated = <String>{};
  final read = _readGraph(currentPath, packageName, scanned, members,
      declarations: declared, libOnly: true, generated: generated);
  if (read == null) return 1;
  final (:graph, :directives, :mains, :packages) = read;

  // What `--report` with no pattern counts: ignored_files narrow it.
  bool inScope(String path) => !ignoreMatchers.any((m) => m.hasMatch('/$path'));
  final roots = _roots(graph, directives, mains, packages, pubspec, packageName,
      files.compilePatterns(reportRoots, 'report_roots entry'));
  final cycles = graph.cycles().where((group) => group.any(inScope)).length;
  final dead = graph.unreachable(roots: roots).where(inScope).length;
  final forbidden = graph
      .forbidden([for (final rule in forbiddenImports) rule.compile()])
      .where((edge) => inScope(edge.$1))
      .length;

  // The packages --where names, an example/ app's included (#259); the graph
  // above leaves the app out, so the counts stay those of --report. One under
  // a test folder is a fixture, data for the tests around it (#273).
  final named = {
    '': packageName,
    ..._subPackages(currentPath, scanned.keys, members, apps: true),
  };
  final untested = _untested(graph, directives, packageName,
          packages: named, generated: generated, ignoreMatchers: ignoreMatchers)
      .length;
  final fixtures = _testFolders(named.keys);
  final ownPackages = named.entries
      .where((package) => !fixtures.any('${package.key}/'.startsWith))
      .toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  // A main() under lib/, bin/ or hook/ of a package, and its library file: a
  // test or a tool script is an entry point --report walks from, not one to
  // start reading at.
  final entryPoints = [
    for (final path in directives.keys)
      if (ownPackages.any((package) {
        final dir = package.key.isEmpty ? '' : '${package.key}/';
        return path == '${dir}lib/${package.value}.dart' ||
            mains.contains(path) &&
                const ['lib/', 'bin/', 'hook/']
                    .any((top) => path.startsWith('$dir$top'));
      }))
        path,
  ]..sort();
  final imports = <String, List<String>>{};
  for (final pair in graph.coupling(featureDepth)) {
    (imports[pair.from] ??= []).add(pair.to);
  }
  const shownNames = 5, shownFiles = 10;
  final features = graph.features(featureDepth);
  final imported = ranked(graph.fanIn(),
      scope: directives.keys.where(inScope).toSet(), top: directives.length);
  final mostImported = imported.take(shownFiles);
  String code(String text) => '`$text`';

  final shown = {for (final feature in features) feature.name};
  sayIssues([
    for (final folder in featureNotes.keys)
      if (!shown.contains(folder))
        'option `feature_notes` has a note for `$folder`, which is no feature '
            'the map shows at feature_depth $featureDepth. Ignoring it.',
  ]);
  final names = _mainNames(graph, declared, featureDepth, inScope);
  // What each feature holds, after the table: its note, and its main names.
  final holds = [
    for (final feature in features)
      if ((featureNotes[feature.name], names[feature.name])
          case (final note, final held) when note != null || held != null) ...[
        '- **${feature.name}**${note == null ? '' : ': $note'}',
        if (held != null)
          '  ${held.take(shownNames).map(code).join(', ')}'
              '${held.length > shownNames ? ' (+${held.length - shownNames} '
                  'more in ${feature.name}/)' : ''}',
      ],
  ];
  _json?['features'] = [
    for (final feature in features)
      {
        'name': feature.name,
        'files': feature.files,
        'names':
            names[feature.name]?.take(shownNames).toList() ?? const <String>[],
        'note': featureNotes[feature.name],
      },
  ];

  final block = [
    _mapStart,
    '## Project map (tidy_imports)',
    '',
    'Packages: ${ownPackages.map((p) => '${code(p.value)} at '
        '${code(p.key.isEmpty ? '.' : p.key)}').join(', ')}',
    if (entryPoints.isNotEmpty)
      'Entry points: ${entryPoints.map(code).join(', ')}',
    if (features.isNotEmpty) ...[
      '',
      '| Feature | Files | Imports | Instability |',
      '|---|---|---|---|',
      for (final feature in features)
        '| ${feature.name} | ${feature.files} | '
            '${imports[feature.name]?.join(', ') ?? '—'} | '
            '${feature.instability?.toStringAsFixed(2) ?? '—'} |',
      if (holds.isNotEmpty) ...['', ...holds],
    ],
    if (mostImported.isNotEmpty) ...[
      '',
      'Start here (the most imported): '
          '${mostImported.map((e) => '${code(e.key)} (${e.value})').join(', ')}'
          '${imported.length > shownFiles ? ' (+${imported.length - shownFiles} '
              'more — `--report --format=json` lists them all)' : ''}',
    ],
    if (forbiddenImports.isNotEmpty) ...[
      '',
      'Rules (forbidden_imports, regular expressions on the path):',
      for (final rule in forbiddenImports)
        '- files matching ${code(rule.from)} may not import files matching '
            '${code(rule.to)}',
    ],
    '',
    'Health: ${_plural(cycles, 'cycle')} · ${_plural(dead, 'dead file')} · '
        '${_plural(forbidden, 'forbidden import')} · '
        '${_plural(untested, 'file')} no test reaches. Run '
        '`dart run tidy_imports --report` for the details.',
    _mapEnd,
  ].join('\n');
  _json?['map'] = block;

  if (writeTo == null) {
    stdout.writeln(block);
    return 0;
  }
  // In the project, and through no link: one can lead out of it.
  final relative =
      files.projectRelative(currentPath, writeTo, mustExist: false);
  var path = currentPath;
  var linked = false;
  for (final segment in relative?.split('/') ?? const <String>[]) {
    path = '$path/$segment';
    linked = linked || FileSystemEntity.isLinkSync(path);
  }
  if (relative == null || linked) {
    _error('--map --write writes a file in the project, not through a link, '
        'and $writeTo is not one.');
    return 1;
  }
  final file = File(path);
  final String before;
  try {
    before = file.existsSync() ? file.readAsStringSync() : '';
  } on FileSystemException catch (e) {
    _error('could not read $writeTo: ${e.osError?.message ?? e.message}');
    return 1;
  }
  // A marker is a line of its own: one quoted in the file's prose is text,
  // and replacing from there cut into it.
  RegExp line(String marker) =>
      RegExp('^${RegExp.escape(marker)}(?=\\r?\$)', multiLine: true);
  final start = before.indexOf(line(_mapStart));
  final end = before.indexOf(line(_mapEnd), max(start, 0));
  if (start < 0 && line(_mapEnd).hasMatch(before) || start >= 0 && end < 0) {
    _error('$writeTo has one of the $_mapStart and $_mapEnd lines without the '
        'other. Fix it by hand; nothing was written.');
    return 1;
  }
  // Written in the file's own line ending, so a CRLF checkout is not stale.
  final firstBreak = before.indexOf('\n');
  final nl = firstBreak > 0 && before[firstBreak - 1] == '\r' ? '\r\n' : '\n';
  final text = block.replaceAll('\n', nl);
  final after = start >= 0
      ? before.replaceRange(start, end + _mapEnd.length, text)
      : before.isEmpty
          ? '$text$nl'
          : '$before${before.endsWith('\n') ? '' : nl}$nl$text$nl';
  if (after == before) {
    stdout.writeln('${'✔'.green()} The map in $writeTo is up to date');
    return 0;
  }
  // From the project root as every path of the document.
  _add('changed', {'path': relative});
  // What the check found, not what went wrong: not in the JSON errors, as an
  // unsorted file is not (#276).
  if (check) {
    stderr.writeln('🚨 the map in $writeTo is out of date. Run '
        '`dart run tidy_imports --map --write $writeTo`.');
    return 1;
  }
  try {
    // rewrite keeps a byte order mark, and reads the file first.
    file.existsSync()
        ? files.rewrite(file, after)
        : file.writeAsStringSync(after);
  } on FileSystemException catch (e) {
    _error('could not write $writeTo: ${e.osError?.message ?? e.message}');
    return 1;
  }
  stdout.writeln('${'✔'.green()} Wrote the map to $writeTo');
  return 0;
}

/// `--setup-agent` (#300): the block of instructions in [writeTo]
/// (`AGENTS.md` by default) between its marker lines, the hook that sorts
/// each Dart file Claude Code writes in `.claude/settings.json`, and the MCP
/// server in `.mcp.json`. Says what it would write, and writes it under
/// [write]; under [check], exits 1 when the block is out of date. Every file
/// is read and edited before the first is written, so one that does not parse
/// stops the run with nothing written. Returns the exit code.
int _setupAgent(
  String currentPath, {
  required String? writeTo,
  required bool write,
  required bool check,
}) {
  final instructions = writeTo ?? 'AGENTS.md';
  final edits = [
    (instructions, putInstructions),
    ('.claude/settings.json', addHook),
    ('.mcp.json', addMcpServer),
  ];
  final writes = <(String, File, String)>[];
  var stale = false;
  for (final (name, edit) in edits) {
    // Only inside the project, and through no link, which could lead out.
    final path = files.projectRelative(currentPath, name, mustExist: false);
    var linked = false;
    var at = currentPath;
    for (final segment in path?.split('/') ?? const <String>[]) {
      at = '$at/$segment';
      linked = linked || FileSystemEntity.isLinkSync(at);
    }
    if (path == null || path.isEmpty || linked) {
      _error('$name is outside the project or reached through a link, and '
          '--setup-agent writes only inside the project. Nothing was '
          'written.');
      return 1;
    }
    final file = File('$currentPath/$path');
    final String? before;
    try {
      before = file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException catch (e) {
      _error('could not read $path: ${e.osError?.message ?? e.message}');
      return 1;
    }
    final Edit edited;
    try {
      edited = edit(before);
    } on FormatException catch (e) {
      _error('$path ${e.message}. Fix it by hand; nothing was written.');
      return 1;
    }
    final (:text, :relaid, :differs) = edited;
    // A block pasted by hand is not one --exit-if-changed can vouch for.
    if (name == instructions && (text != null || differs != null)) {
      stale = true;
    }
    if (differs != null) {
      _warn('$path $differs.');
      continue;
    }
    if (text == null) {
      stdout.writeln('${'✔'.green()} $path is up to date');
      continue;
    }
    if (relaid) {
      _warn('$path is laid out otherwise than tidy_imports writes JSON, so '
          'adding the entry lays out the rest of it again too.');
    }
    final diff = unifiedDiff(before ?? '', text, path);
    _add('changed', {'path': path, 'diff': diff});
    if (!write) stdout.write('Would write $path:\n$diff');
    writes.add((path, file, text));
  }

  // What the check found, not what went wrong: not in the JSON errors.
  if (check && stale) {
    stderr.writeln('🚨 the tidy_imports block in $instructions is out of '
        'date. Run `dart run tidy_imports --setup-agent --apply'
        '${writeTo == null ? '' : ' --write $writeTo'}`.');
    return 1;
  }
  if (!write) {
    if (writes.isNotEmpty) {
      stdout.writeln('Nothing was written: --setup-agent --apply writes it.');
    }
    return 0;
  }
  for (final (path, file, text) in writes) {
    try {
      file.parent.createSync(recursive: true);
      // rewrite keeps a byte order mark, and reads the file first.
      file.existsSync()
          ? files.rewrite(file, text)
          : file.writeAsStringSync(text);
    } on FileSystemException catch (e) {
      _error('could not write $path: ${e.osError?.message ?? e.message}');
      return 1;
    }
    stdout.writeln('${'✔'.green()} Wrote $path');
  }
  return 0;
}

/// The kinds of declaration `--map` names under a feature: what a reader
/// looks for first, not its variables.
const _mapKinds = {
  'class',
  'mixin',
  'enum',
  'extension',
  'extension type',
  'typedef',
  'function',
};

/// The public names of each feature at [depth] that has one, main first
/// (#301): the names of [declared] files in [scope], ranked by how many files
/// outside the feature import the file that declares them, then by how many
/// import it at all (a barrel's files rank by their use inside), then by
/// name. A part's names rank by its library's importers. `main` and names
/// with a `$`, which generated code writes, are left out.
Map<String, List<String>> _mainNames(
  ImportGraph graph,
  Map<String, ({List<Declaration> declarations, bool isPart})> declared,
  int depth,
  bool Function(String file) scope,
) {
  final importers = graph.importers;
  final byFeature = <String, List<(String, int, int)>>{};
  for (final MapEntry(key: file, value: (:declarations, isPart: _))
      in declared.entries) {
    final feature = graph.featureOf(file, depth);
    if (feature == null || !scope(file)) continue;
    final users = importers[_libraryOf(file, declared, importers)] ?? const {};
    final outside =
        users.where((user) => graph.featureOf(user, depth) != feature).length;
    for (final declaration in declarations) {
      final name = declaration.name;
      if (_mapKinds.contains(declaration.kind) &&
          name != 'main' &&
          !name.contains(r'$')) {
        (byFeature[feature] ??= []).add((name, outside, users.length));
      }
    }
  }
  return {
    for (final MapEntry(key: feature, value: candidates) in byFeature.entries)
      feature: {
        for (final (name, _, _) in candidates
          ..sort((a, b) => a.$2 != b.$2
              ? b.$2.compareTo(a.$2)
              : a.$3 != b.$3
                  ? b.$3.compareTo(a.$3)
                  : a.$1.compareTo(b.$1)))
          name,
      }.toList(),
  };
}

/// The `test/` and `integration_test/` folders of the packages in [dirs],
/// with a trailing `/`: where the tests `dart test` runs live.
List<String> _testFolders(Iterable<String> dirs) => [
      for (final dir in dirs)
        for (final folder in const ['test', 'integration_test'])
          dir.isEmpty ? '$folder/' : '$dir/$folder/',
    ];

/// Every file that reaches one of [targets], with the next file on its
/// shortest way there; null for a target itself. Walks [importers]
/// breadth-first from every target at once.
Map<String, String?> _toward(
  Map<String, Set<String>> importers,
  List<String> targets,
) {
  final toward = <String, String?>{for (final path in targets) path: null};
  final queue = [...toward.keys];
  for (var i = 0; i < queue.length; i++) {
    for (final importer in [...?importers[queue[i]]]..sort()) {
      if (toward.containsKey(importer)) continue;
      toward[importer] = queue[i];
      queue.add(importer);
    }
  }
  return toward;
}

/// `--why`: the shortest chain of imports, exports and parts from the file
/// [fromArg] to [toArg], a file or any file of a folder, with the directive
/// that makes each step (#305). Reads the graph `--deps` reads. No chain is an
/// answer, exit 0. Returns the exit code.
int _why(
  String currentPath,
  String packageName,
  String fromArg,
  String toArg, {
  required List<String> includeFiles,
  required List<String> members,
}) {
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final read =
      _readGraph(currentPath, packageName, scanned, members, apps: true);
  if (read == null) return 1;
  final (:graph, :directives, mains: _, packages: _) = read;

  final from = _graphPath(currentPath, packageName, graph, fromArg);
  if (from == null || !directives.containsKey(from)) {
    _error('$fromArg is not a Dart file in the import graph. --why starts at '
        'a path from the project root, such as lib/main.dart, or a package: '
        'URI.');
    return 1;
  }
  final to = _graphPath(currentPath, packageName, graph, toArg);
  final targets = [
    if (to != null)
      for (final file in directives.keys)
        if (file == to || to.isEmpty || file.startsWith('$to/')) file,
  ]..sort();
  if (targets.isEmpty) {
    _error('$toArg is not a Dart file in the import graph, or a folder that '
        'holds one. --why ends at a path from the project root, such as '
        'lib/data/, or a package: URI.');
    return 1;
  }
  if (targets.contains(from)) {
    _error(from == to
        ? '--why takes two different files, and both are $from.'
        : '$fromArg is already in $toArg, so --why has no chain to look for.');
    return 1;
  }

  final toward = _toward(graph.importers, targets);
  final chain = <({String from, int line, String directive, String to})>[];
  for (var file = from, next = toward[from]; next != null;) {
    final step = sort
        .directiveSources(_lines(currentPath, file) ?? const [])
        .where((directive) => directive.uris.any((uri) =>
            resolveUri(uri,
                from: file,
                packageName: packageName,
                packages: graph.packages) ==
            next))
        .firstOrNull;
    // Only a file that changed since the graph was read.
    if (step == null) {
      _error('could not read the import of $next in $file.');
      return 1;
    }
    chain.add((from: file, line: step.line, directive: step.source, to: next));
    file = next;
    next = toward[file];
  }

  _json?['why'] = {
    'from': from,
    'to': to,
    'chain': [
      for (final step in chain)
        {
          'from': step.from,
          'line': step.line,
          'directive': step.directive,
          'to': step.to,
        },
    ],
  };
  if (chain.isEmpty) {
    stdout.writeln('No chain of imports leads from $from to $toArg.');
    return 0;
  }
  stdout.writeln(from);
  final width = chain.fold(0, (w, step) => max(w, step.to.length));
  for (final step in chain) {
    stdout.writeln('  → ${step.to.padRight(width)}   '
        'line ${step.line}: ${step.directive}');
  }
  return 0;
}

/// `--affected`: the tests a change reaches (#141). The changed files are
/// [paths], from the project root, or with [since] what git says changed
/// since that ref. A Dart file selects every test that reaches it in the graph
/// `--deps` walks. What imports cannot trace selects every test under its
/// package. Prints them as [format] says: `text` with the reason for each,
/// `paths` one per line, or `json`. Returns the exit code.
int _affected(
  String currentPath,
  String packageName,
  List<String> paths,
  String? since, {
  required List<String> includeFiles,
  required List<String> members,
  required String format,
}) {
  final changed = <String>{};
  if (since != null) {
    final fromGit = _changedSince(currentPath, since);
    if (fromGit == null) return 1;
    changed.addAll(fromGit);
  }
  void notFound(String arg) => _error('$arg is not a file in the project. '
      '--affected takes paths from the project root, such as lib/main.dart, '
      'or package: URIs; a deleted file comes from git, with --since.');
  for (final arg in paths) {
    // A package: URI needs the graph, read below.
    if (arg.startsWith('package:')) continue;
    final path = files.projectRelative(currentPath, arg);
    if (path == null) {
      notFound(arg);
      return 1;
    }
    changed.add(path);
  }

  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final read =
      _readGraph(currentPath, packageName, scanned, members, apps: true);
  if (read == null) return 1;
  // Resolved as --where resolves it (#266).
  for (final arg in paths.where((arg) => arg.startsWith('package:'))) {
    final path = resolveUri(arg,
        from: '', packageName: packageName, packages: read.graph.packages);
    if (path == null || !read.directives.containsKey(path)) {
      notFound(arg);
      return 1;
    }
    changed.add(path);
  }

  // A changed Dart file the walk did not read, a deleted one above all, is
  // still what its importers name: as a node, their directives resolve to it.
  // So git's text of the importers at the base ref is not needed: an importer
  // that changed since is a changed file itself.
  final dart = changed.where((path) => path.endsWith('.dart')).toList()..sort();
  // One on disk that the walk did not read was not looked at (#425): "0 tests"
  // alone would pass for an answer. A deleted one is expected (--since).
  final unread = dart
      .where((path) =>
          !read.directives.containsKey(path) &&
          File('$currentPath/$path').existsSync())
      .toList();
  if (unread.isNotEmpty) {
    final more = unread.length > 3 ? ' (+${unread.length - 3} more)' : '';
    _warn('did not read ${unread.take(3).join(', ')}$more, so tests may be '
        'missing. A file outside the folders scanned is read with '
        'include_files, or by a run inside its package.');
  }
  final graph = dart.every(read.directives.containsKey)
      ? read.graph
      : ImportGraph.build(
          {for (final path in dart) path: const [], ...read.directives},
          packageName,
          packages: read.packages,
        );
  final testFolders = _testFolders(graph.packages.keys);
  bool isTest(String file) =>
      file.endsWith('_test.dart') && testFolders.any(file.startsWith);
  final tests = read.directives.keys.where(isTest).toList()..sort();

  final importers = graph.importers;
  final toward = _toward(importers, dart);

  // Each test with the file that selects it, and the files between when
  // imports lead there; null when they do not.
  final selected = <String, ({String because, List<String>? through})>{};
  for (final test in tests) {
    if (!toward.containsKey(test)) continue;
    final chain = [test];
    for (var next = toward[test]; next != null; next = toward[next]) {
      chain.add(next);
    }
    selected[test] = (
      because: chain.last,
      through: chain.sublist(1, max(1, chain.length - 1)),
    );
  }
  // What imports cannot trace selects every test it may reach. A changed file
  // that is not Dart (pubspec.yaml, an asset): those under its package, a
  // nested package's too. A file under a test folder that is not a test and
  // that nothing imports, which a test loads some other way
  // (flutter_test_config.dart) or nothing does: those in that folder. A
  // package inside a test folder is a fixture, data for the tests around it,
  // so the outermost test folder decides: a fixture's own scope ran none.
  String longest(Iterable<String> prefixes) =>
      prefixes.fold('', (a, b) => b.length > a.length ? b : a);
  final untraced = {
    for (final path in changed.toList()..sort())
      if (!path.endsWith('.dart'))
        path: longest(graph.packages.keys.map((dir) => '$dir/').where(
            (dir) => path.startsWith(dir) && !testFolders.any(dir.startsWith))),
    for (final file in toward.keys)
      if (!isTest(file) &&
          !importers.containsKey(file) &&
          testFolders.any(file.startsWith))
        file: testFolders
            .where(file.startsWith)
            .reduce((a, b) => b.length < a.length ? b : a),
  };
  untraced.forEach((file, scope) {
    for (final test in tests) {
      if (test.startsWith(scope)) {
        selected.putIfAbsent(test, () => (because: file, through: null));
      }
    }
  });

  // The shortest chain first (#402): a changed test, then those that import a
  // change. A test that no chain leads to goes last.
  int steps(String test) => switch (selected[test]!) {
        (because: _, through: null) => graph.edges.length,
        (:final because, through: _) when because == test => 0,
        (because: _, :final through?) => through.length + 1,
      };
  final affected = selected.keys.toList()
    ..sort((a, b) {
      final byLength = steps(a).compareTo(steps(b));
      return byLength != 0 ? byLength : a.compareTo(b);
    });
  for (final test in affected) {
    final (:because, :through) = selected[test]!;
    _add('affected', {'path': test, 'because': because, 'through': through});
  }
  if (format == 'paths') {
    // For `xargs dart test` at the root, which runs the root's tests and its
    // workspace members': another package's (an example/ app, a sub-package
    // outside the workspace) do not resolve there (#295). flutter test runs
    // integration tests alone, never with unit tests (#320).
    final elsewhere = <String>{};
    var left = 0;
    final integration = <String>{};
    var apart = 0;
    for (final test in affected) {
      final dir =
          longest(graph.packages.keys.where((dir) => test.startsWith('$dir/')));
      if (dir.isNotEmpty && !members.contains(dir)) {
        elsewhere.add(dir);
        left++;
      } else if (test.startsWith(
          dir.isEmpty ? 'integration_test/' : '$dir/integration_test/')) {
        integration.add(dir.isEmpty ? 'the root' : dir);
        apart++;
      } else {
        stdout.writeln(test);
      }
    }
    if (left > 0) {
      _warn('left out ${_plural(left, 'affected test')} of other packages, '
          'which dart test cannot run from here. Run '
          '${left == 1 ? 'it' : 'them'} inside ${elsewhere.join(', ')}.');
    }
    if (apart > 0) {
      _warn('left out ${_plural(apart, 'affected integration test')}, which '
          'flutter test cannot run with unit tests. Run '
          '${apart == 1 ? 'it' : 'them'} with flutter test integration_test '
          'from ${integration.join(', ')}.');
    }
    return 0;
  }
  // Said for none too: silence read as a run that did not happen (#271).
  stdout.writeln('${_plural(changed.length, 'changed file')} → '
      '${affected.length} of ${_plural(tests.length, 'test')}');
  final width = affected.fold(0, (w, test) => max(w, test.length));
  for (final test in affected) {
    final (:because, :through) = selected[test]!;
    final why = switch (through) {
      null when because.endsWith('.dart') =>
        'nothing imports $because: every test in its folder',
      null => '$because is not Dart: every test of its package',
      _ when because == test => 'changed',
      [] => 'imports $because',
      final via => '→ ${[...via, because].join(' → ')}',
    };
    stdout.writeln('  ${test.padRight(width)}  $why');
  }
  return 0;
}

/// The files changed since [ref], as paths from [currentPath], which git
/// lists relative to it: what differs between the working tree and the commit
/// [ref] and HEAD share, committed or not, with a deleted file and both sides
/// of a rename, and the files git does not track yet. Null, once the error is
/// said, when git cannot answer.
List<String>? _changedSince(String currentPath, String ref) {
  const what = 'the changed files';
  final base = _mergeBase(currentPath, ref, what);
  if (base == null) return null;
  final diff = _git(currentPath,
      ['diff', '--name-only', '--no-renames', '--relative', '-z', base], what);
  if (diff == null) return null;
  final untracked = _git(
      currentPath, ['ls-files', '--others', '--exclude-standard', '-z'], what);
  if (untracked == null) return null;
  return [
    for (final path in '$diff$untracked'.split('\x00'))
      if (path.isNotEmpty) path,
  ];
}

/// What `git` [args] prints, run in [currentPath]: with [_treeAt]'s
/// `cat-file`, the one place that runs git. Each argument is one, never
/// through a shell, and a `--since` ref never starts with `-`. When git fails,
/// [out] is null and [said] the first line of its error; when it cannot run,
/// [ran] is false and [said] is why.
({String? out, String said, bool ran}) _runGit(
    String currentPath, List<String> args) {
  // A file name in another encoding must not end the run.
  const encoding = Utf8Codec(allowMalformed: true);
  try {
    final result = Process.runSync('git', args,
        workingDirectory: currentPath,
        stdoutEncoding: encoding,
        stderrEncoding: encoding);
    return (
      out: result.exitCode == 0 ? '${result.stdout}' : null,
      said: '${result.stderr}'.trim().split('\n').first,
      ran: true,
    );
  } on ProcessException catch (e) {
    return (out: null, said: e.message, ran: false);
  }
}

/// What `git` [args] prints for `--since`. Null, once the error is said with
/// [what] `--since` reads and [hint], when git cannot run or fails.
String? _git(String currentPath, List<String> args, String what,
    {String hint = ''}) {
  final (:out, :said, :ran) = _runGit(currentPath, args);
  if (out != null) return out;
  _error(ran
      ? '--since reads $what from git, and `git ${args.join(' ')}` '
          'failed${said.isEmpty ? '' : ': $said'}'
          '${said.endsWith('.') ? '' : '.'}$hint'
      : '--since reads $what from git, which could not run: $said');
  return null;
}

/// The commit [ref] and HEAD share, which `--since` compares with.
String? _mergeBase(String currentPath, String ref, String what) =>
    _git(currentPath, ['merge-base', ref, 'HEAD'], what,
            hint: ' A ref that is not fetched is not there: a CI checkout '
                'needs fetch-depth: 0.')
        ?.trim();

/// The project's Dart files and pubspecs as they were at the commit [ref] and
/// HEAD share, written into a new temporary folder the caller deletes, and
/// that commit (#298). Nothing in the repository is written: git lists the
/// tree and prints each file, and the index and the worktrees stay as they
/// are. Only regular files are written, never a link, and none whose path
/// could leave the folder or lies in a folder the walk never enters (`.x/`).
/// Two kinds of file the report reads [now] are copied from the working tree
/// instead: one git ignores whose importer or owner was there at the ref
/// (generated code, never committed, or every cycle through it would be
/// new), and one in a submodule, whose files the tree does not hold. Null,
/// once the error is said, when git cannot answer.
Future<({Directory dir, String commit})?> _treeAt(
  String currentPath,
  String ref,
  ImportGraph now,
) async {
  final what = 'the project at $ref';
  final commit = _mergeBase(currentPath, ref, what);
  if (commit == null) return null;
  final tree = _git(currentPath, ['ls-tree', '-r', '-z', '-l', commit], what);
  if (tree == null) return null;
  // --directory names an ignored folder (build/, .dart_tool/) once, unread.
  final ignored = _git(
      currentPath,
      [
        'ls-files',
        '-z',
        '--others',
        '--ignored',
        '--exclude-standard',
        '--directory',
      ],
      what);
  if (ignored == null) return null;

  // Path -> blob and its size, from `<mode> <type> <object> <size>\t<path>`,
  // the path relative to the project; and the submodules.
  final blobs = <String, (String, int)>{};
  final submodules = <String>[];
  for (final entry in tree.split('\x00')) {
    final tab = entry.indexOf('\t');
    if (tab < 0) continue;
    final [mode, _, blob, size, ...] =
        entry.substring(0, tab).split(RegExp(' +'));
    final path = entry.substring(tab + 1);
    final segments = path.split('/');
    final name = segments.last;
    if (mode == '160000') submodules.add('$path/');
    if (mode.startsWith('100') &&
        (name.endsWith('.dart') || name == 'pubspec.yaml') &&
        !path.contains(RegExp(r'[\\:]')) &&
        segments
            .take(segments.length - 1)
            .every((s) => s.isNotEmpty && !s.startsWith('.'))) {
      blobs[path] = (blob, int.parse(size));
    }
  }

  final dir = Directory.systemTemp.createTempSync('tidy_imports_since_');
  var done = false;
  try {
    // One process for every file: `git show` would be one for each. Its
    // output, `<object> blob <size>\n<content>\n` for each in the order
    // asked, goes straight into one buffer of that size.
    final bytes = Uint8List(blobs.values.fold(
        0,
        (sum, blob) =>
            sum + '${blob.$1} blob ${blob.$2}\n'.length + blob.$2 + 1));
    var at = 0;
    final git = await Process.start('git', ['cat-file', '--batch'],
        workingDirectory: currentPath);
    final read = git.stdout.forEach((chunk) {
      if (at + chunk.length <= bytes.length) {
        bytes.setRange(at, at + chunk.length, chunk);
      }
      at += chunk.length;
    });
    final errors =
        git.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
    for (final (blob, _) in blobs.values) {
      git.stdin.writeln(blob);
    }
    await git.stdin.close();
    await read;
    if (await git.exitCode != 0) {
      final said = (await errors).trim().split('\n').first;
      _error('--since reads $what from git, and `git cat-file --batch` '
          'failed${said.isEmpty ? '.' : ': $said'}');
      return null;
    }
    if (at != bytes.length) {
      _error('--since reads $what from git, and `git cat-file --batch` gave '
          '$at bytes where the tree holds ${bytes.length}.');
      return null;
    }
    at = 0;
    for (final MapEntry(key: path, value: (blob, size)) in blobs.entries) {
      at += '$blob blob $size\n'.length;
      File('${dir.path}/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.sublistView(bytes, at, at + size));
      at += size + 1;
    }

    final ignoredPaths = ignored.split('\x00').toSet();
    final ignoredDirs = [
      for (final path in ignoredPaths)
        if (path.endsWith('/')) path,
    ];
    final importers = now.importers;
    // shortcut: an ignored file only another ignored file imports is left
    // out; walk the importers to a fixed point if generated code chains.
    for (final path in now.edges.keys) {
      final copied = !blobs.containsKey(path) &&
          (submodules.any(path.startsWith) ||
              (ignoredPaths.contains(path) ||
                      ignoredDirs.any(path.startsWith)) &&
                  (importers[path] ?? const <String>{}).any(blobs.containsKey));
      if (!copied) continue;
      File('${dir.path}/$path').parent.createSync(recursive: true);
      File('$currentPath/$path').copySync('${dir.path}/$path');
    }
    done = true;
    return (dir: dir, commit: commit);
  } on FileSystemException catch (e) {
    _error('--since could not copy $what into ${dir.path}: '
        '${e.osError?.message ?? e.message}');
    return null;
  } finally {
    if (!done) dir.deleteSync(recursive: true);
  }
}

/// Every sub-package under `packages/`, as directory -> name, read from each
/// one's pubspec. Without this a monorepo's `package:core/x.dart` never
/// resolved, and its cycles and dead files were silently invisible.
///
/// Any other package is found from the [scanned] files themselves, by the
/// nearest pubspec above each one, as the sorter finds it: one `include_files`
/// brings in (`apps/mobile/`, #33), or one nested in a walked folder
/// (`src/server/`, `test/fixtures/app/`), whose `package:` URIs resolved to
/// nothing, so `--move` left them broken and its cycles went unseen (#147).
/// Files under the folders only `--report` reads keep their old place: an
/// `example/` app is an entry point, not a library to report dead files in —
/// unless the root pubspec's `workspace:` lists it among the [members] (#79),
/// or [apps] asks for it: `--deps`, `--where` and `--affected` name the app's
/// own files and tests, and its `package:` imports resolved to nothing there
/// (#236, #259).
Map<String, String> _subPackages(
  String currentPath,
  Iterable<String> scanned,
  List<String> members, {
  bool apps = false,
}) {
  final found = <String, String>{};
  // The sorter's own walk: a `listSync(recursive: true)` here followed links,
  // so a Flutter app's `.plugin_symlinks/` took the report into the pub cache.
  for (final entity
      in files.filesNamed(currentPath, 'packages', 'pubspec.yaml')) {
    // A pubspec that does not parse belongs to no package we can name.
    final name = _pubspecName(entity.parent.path);
    if (name != null) found[_relative(currentPath, entity.parent.path)] = name;
  }
  for (final dir in members) {
    final name = _pubspecName('$currentPath/$dir');
    if (name != null) found[dir] = name;
  }

  final names = <String, String?>{};
  for (final path in scanned) {
    final top = _relative(currentPath, path).split('/').first;
    if (!apps && files.reportDirectories.contains(top)) continue;
    final owner = _owningPackage(currentPath, path, '', names);
    if (owner.root != currentPath) {
      found[_relative(currentPath, owner.root)] = owner.name;
    }
  }
  return found;
}

/// The packages the root pubspec's `workspace:` lists (Dart 3.6+, #79), as
/// project-relative directories: melos 7 and newer read the same list.
///
/// An entry is matched against the packages [files.filesNamed] reaches in the
/// top folder the entry starts in, every folder of a package included, so a member behind a link, or above
/// the project (`../shared`, which pub refuses too), is never one; nor is the
/// root (`.`). An entry that names no package — missing, or
/// with no pubspec — is left out without a word, as an `include_files` entry
/// that matches nothing is; `dart pub get` already says that one.
List<String> _workspaceMembers(String currentPath, Object? workspace) {
  if (workspace is! List) return const [];
  // shortcut: of the glob syntax pub reads since Dart 3.11 (`apps/*`), only
  // `*` within one segment is: `**` reaches no deeper, and `?`, `[…]` and
  // `{…}` are literal. Read entries with package:glob, as pub does, when a
  // user's workspace needs more.
  final entries = <RegExp>[];
  final tops = <RegExp>[];
  for (final entry in workspace) {
    if (entry is! String) continue;
    final segments = [
      for (final segment in entry.split('/'))
        if (segment.isNotEmpty && segment != '.')
          segment.split('*').map(RegExp.escape).join('[^/]*'),
    ];
    if (segments.isEmpty) continue;
    entries.add(RegExp('^${segments.join('/')}\$'));
    tops.add(RegExp('^${segments.first}\$'));
  }

  // Only the top folders an entry starts in are walked, skipped as the walk
  // from the root skips them: the whole root holds folders no member is in,
  // and one that cannot be listed (a Docker volume) failed every run (#103).
  final members = <String>[];
  if (entries.isEmpty) return members;
  for (final top in Directory(currentPath).listSync(followLinks: false)) {
    final name = files.toPosix(top.path).split('/').last;
    if (top is! Directory ||
        name.startsWith('.') ||
        name == 'build' ||
        !tops.any((t) => t.hasMatch(name))) {
      continue;
    }
    for (final pubspec in files.filesNamed(currentPath, name, 'pubspec.yaml')) {
      final dir = _relative(currentPath, pubspec.parent.path);
      if (entries.any((e) => e.hasMatch(dir))) members.add(dir);
    }
  }
  return members;
}

/// Every Dart file that may point at another: the sorter's directories, the
/// report's ([files.reportDirectories]), `include_files` and the workspace
/// [members], each sub-package read whole — its `tool/` and `example/` import
/// too, though they are never sorted (#152). Throws a [FileSystemException] on
/// a folder it cannot list.
Map<String, File> _importers(
  String currentPath,
  List<String> includeFiles,
  List<String> members,
) =>
    files.dartFiles(
      currentPath,
      const [],
      extraDirectories: files.reportDirectories,
      includeFiles: includeFiles,
      members: members,
      wholePackages: true,
    );

/// Moves each `(from, to)` of [pairs], a Dart file or a folder with all it
/// holds, rewrites every directive that points at a moved Dart file and the
/// moved files' own relative ones, and sorts what it touched the way the run
/// sorts it: an importer when it is one of [runFiles], a moved file when its
/// new path is walked and not ignored. Returns the exit code.
///
/// Every file `--report` reads is an importer, a generated or an ignored one
/// too: a directive left pointing at an old path breaks the build. The whole
/// batch is read and decided before the first write, and each file is
/// rewritten once, with the final URIs (#140). A refusal writes nothing: a
/// bad path, a target that exists, a file it cannot write, or an import cycle
/// or a [forbiddenImports] break that the move would add.
int _move(
  String currentPath,
  String packageName, {
  required List<(String, String)> pairs,
  required List<String> includeFiles,
  required List<String> members,
  required Map<String, File> runFiles,
  required List<RegExp> ignoreMatchers,
  required List<ForbiddenImport> forbiddenImports,
  required ({sort.ImportSortData result, String output})? Function(
    String filePath,
    String rawContent,
  ) sortContent,
  required bool dryRun,
  required bool showDiff,
}) {
  Never fail(String why) {
    _error(why);
    exit(1);
  }

  // Each pair as paths from the project root, and whether it moves a folder.
  final moves = <(String, String, bool)>[];
  final names = <String, String?>{};
  for (final (fromArg, toArg) in pairs) {
    final from = files.projectRelative(currentPath, fromArg, mustExist: false);
    final to = files.projectRelative(currentPath, toArg, mustExist: false);
    if (from == null || to == null) {
      fail('--move takes paths inside the project, and '
          '${from == null ? fromArg : toArg} is outside it.');
    }
    if (from.isEmpty) {
      fail('--move moves what is in the project, not all of it.');
    }
    final type =
        FileSystemEntity.typeSync('$currentPath/$from', followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      fail('$from does not exist, so --move has nothing to move.');
    }
    final folder = type == FileSystemEntityType.directory;
    if (!folder &&
        !files.walks(currentPath, from,
            includeFiles: includeFiles, members: members)) {
      fail('--move moves a Dart file tidy_imports walks, or a folder, and '
          '$from is not one.');
    }
    // A package's `package:` name and pubspec stay where they are, so its
    // importers would be rewritten to paths that no longer resolve.
    try {
      if (folder &&
          files.filesNamed(currentPath, from, 'pubspec.yaml').isNotEmpty) {
        fail('$from holds a pubspec.yaml, and --move does not move a package.');
      }
    } on FileSystemException catch (e) {
      // One under tool/, which no walk before this one lists (#337).
      fail(_unlistable(currentPath, e));
    }
    if (!folder && !to.endsWith('.dart')) {
      fail('--move moves a Dart file to a Dart file, and $to does not end in '
          '.dart.');
    }
    if (FileSystemEntity.typeSync('$currentPath/$to', followLinks: false) !=
        FileSystemEntityType.notFound) {
      fail('$to already exists, and --move never writes over it.');
    }
    // Its importers would name a package their pubspec does not depend on.
    final home =
        _owningPackage(currentPath, '$currentPath/$from', packageName, names);
    final away =
        _owningPackage(currentPath, '$currentPath/$to', packageName, names);
    if (home.root != away.root) {
      fail('$from is in package ${home.name}, and $to would be in package '
          '${away.name}. --move does not move code across packages.');
    }
    moves.add((from, to, folder));
  }
  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    _error(_unlistable(currentPath, e));
    return 1;
  }
  final packages = _subPackages(currentPath, scanned.keys, members);
  final sorted = {
    for (final path in runFiles.keys) _relative(currentPath, path)
  };
  // shortcut: a sub-package's own ignored_files and include_files are not read
  // for a new path; read them here if a move into such a folder gets sorted.
  bool sortsAt(String path) =>
      files.walks(currentPath, path,
          includeFiles: includeFiles, members: members) &&
      !ignoreMatchers.any((m) => m.hasMatch('/$path'));

  // A file's parts in its folder go with it, as in a folder move (#279). One
  // not generated yet only has its URI aimed at the new folder. A rename in
  // the same folder leaves them, and rewrites their part of.
  final named = moves.length;
  final unbuilt = <String, String>{};
  // A copy: the loop adds to moves. Not [...moves], which crashes Dart 3.0.
  for (final (from, to, folder) in moves.toList()) {
    final dir = from.substring(0, from.lastIndexOf('/') + 1);
    if (folder || to.startsWith(dir) && !to.contains('/', dir.length)) {
      continue;
    }
    final List<int> bytes;
    try {
      bytes = File('$currentPath/$from').readAsBytesSync();
    } on FileSystemException catch (e) {
      fail('could not read $from: ${e.osError?.message ?? e.message}');
    }
    for (final uri in sort
        .partUris(utf8.decode(bytes, allowMalformed: true).split('\n'))) {
      final part = resolveUri(uri,
          from: from, packageName: packageName, packages: packages);
      if (part == null ||
          !part.startsWith(dir) ||
          part.contains('/', dir.length) ||
          moves.any((move) => move.$1 == part)) {
        continue;
      }
      final next =
          to.substring(0, to.lastIndexOf('/') + 1) + part.substring(dir.length);
      if (!File('$currentPath/$part').existsSync()) {
        unbuilt[part] = next;
      } else if (FileSystemEntity.typeSync('$currentPath/$next',
              followLinks: false) !=
          FileSystemEntityType.notFound) {
        fail('$next already exists, and --move never writes over it.');
      } else {
        moves.add((part, next, false));
      }
    }
  }

  // No path twice and none inside another, so each file moves once and the
  // renames can run in any order.
  final paths = [
    for (final (from, to, _) in moves) ...[from, to]
  ];
  for (final (i, a) in paths.indexed) {
    for (final b in paths.skip(i + 1)) {
      if (a == b) fail('$a is named twice, and --move moves a path once.');
      final (outer, inner) = b.startsWith('$a/') ? (a, b) : (b, a);
      if (inner.startsWith('$outer/')) {
        fail('$inner is inside $outer, and one move takes no path inside '
            'another of its paths.');
      }
    }
  }

  // Where each moved Dart file goes, and each other file a folder takes along.
  final dartMoves = <String, String>{};
  final along = <String, String>{};
  for (final (from, to, folder) in moves) {
    if (!folder) {
      dartMoves[from] = to;
      continue;
    }
    final inside = [
      for (final path in scanned.keys.map((f) => _relative(currentPath, f)))
        if (path.startsWith('$from/')) path,
    ];
    if (!inside.any((path) => files.walks(currentPath, path,
        includeFiles: includeFiles, members: members))) {
      fail('$from holds no Dart file tidy_imports walks, so --move has '
          'nothing to move.');
    }
    for (final path in inside) {
      dartMoves[path] = '$to${path.substring(from.length)}';
    }
    try {
      for (final entity in Directory('$currentPath/$from')
          .listSync(recursive: true, followLinks: false)) {
        final path = _relative(currentPath, entity.path);
        if (entity is File && !dartMoves.containsKey(path)) {
          along[path] = '$to${path.substring(from.length)}';
        }
      }
    } on FileSystemException catch (e) {
      fail(_unlistable(currentPath, e));
    }
  }
  // A folder maps a path under it that is not there yet, an unbuilt part.
  // So does a file, for the parts in its folder.
  final rewrites = {
    ...dartMoves,
    ...unbuilt,
    for (final (from, to, folder) in moves)
      if (folder) from: to,
  };
  for (final to in dartMoves.values) {
    if (!files.reaches(currentPath, to)) {
      fail('$to goes through a link, a hidden folder or a package\'s build/, '
          'where no run looks for it, so --move does not put a file there.');
    }
  }

  // Each file's directives before the move, and after it at its new path.
  final was = <String, List<String>>{};
  final will = <String, List<String>>{};
  // Where each file ends up -> where it is, its byte order mark, its text and
  // the text to write there.
  final changes =
      <String, ({String path, String mark, String before, String after})>{};
  // From under lib/, no URI reaches a file outside every lib/ (#278).
  final unreachable = <String>[];
  for (final entry in scanned.entries) {
    final path = _relative(currentPath, entry.key);
    final at = dartMoves[path] ?? path;
    final List<int> bytes;
    try {
      bytes = entry.value.readAsBytesSync();
    } on FileSystemException catch (e) {
      fail('could not read $path: ${e.osError?.message ?? e.message}');
    }
    // Directives are ASCII: a Latin-1 comment in a file that does not point
    // at a moved one must not stop the move.
    final before = utf8.decode(bytes, allowMalformed: true);
    var after = sort
        .rewriteForMoves(
          before.split('\n'),
          file: path,
          moves: rewrites,
          packageName: packageName,
          packages: packages,
          unreachable: (target) => unreachable.add('after the move, $at would '
              'import $target, which is outside every lib/, and no import '
              'under lib/ reaches it.'),
        )
        .join('\n');
    was[path] = sort.directiveUris(const LineSplitter().convert(before));
    will[at] = after == before
        ? was[path]!
        : sort.directiveUris(const LineSplitter().convert(after));
    if (after == before && at == path) continue;
    try {
      utf8.decode(bytes);
    } on FormatException catch (e) {
      fail('could not read $path: ${e.message}');
    }
    if (at != path ? sortsAt(at) : sorted.contains(path)) {
      final result = sortContent('$currentPath/$at', after);
      if (result != null && result.result.updated) after = result.output;
    }
    changes[at] = (
      path: path,
      mark: files.byteOrderMark(bytes),
      before: before,
      after: after,
    );
  }

  // A move keeps every edge, but an import that pointed at nothing can now
  // reach a moved file, and forbidden_imports read paths. What the move would
  // add is refused, what is there already is not (#140).
  final back = {for (final e in dartMoves.entries) e.value: e.key};
  final added = [
    ...unreachable,
    ..._addedProblems(
      ImportGraph.build(was, packageName, packages: packages),
      ImportGraph.build(will, packageName, packages: packages),
      forbiddenImports,
      old: (path) => back[path] ?? path,
      what: 'move',
    ),
  ];
  if (added.isNotEmpty) {
    for (final problem in added) {
      _error(problem);
    }
    return 1;
  }

  // A write refused after the renames left the tree half moved, so every file
  // to rewrite is opened for writing first, a moved one at its old path. It
  // writes nothing, so a dry run checks too, and refuses what the run would.
  // shortcut: a write that fails past this check (a full disk) still leaves it
  // half moved; undo the earlier writes and the renames if that shows up.
  for (final change in changes.values) {
    if (change.after == change.before) continue;
    try {
      File('$currentPath/${change.path}')
          .openSync(mode: FileMode.append)
          .closeSync();
    } on FileSystemException catch (e) {
      fail('could not write ${change.path}: '
          '${e.osError?.message ?? e.message}, so nothing was moved.');
    }
  }
  // A dry run skips the renames, so it checks what they would meet, reading
  // only (#339): the nearest path above <to> that exists must be a folder,
  // and on POSIX it, <from>'s folder and a folder moved to another parent
  // (its `..` changes) need a write bit. Windows' read-only attribute does
  // not stop a rename; an owner or an ACL is left to the run, which puts back
  // the renames before the one that fails.
  // shortcut: root writes a folder with no write bit, so a dry run as root
  // refuses one the run would move; ask access(2) if that shows up.
  if (dryRun) {
    for (final (from, to, folder) in moves) {
      final source = File('$currentPath/$from').parent.path;
      final why = _blocked(currentPath, to, [
        source,
        if (folder && source != File('$currentPath/$to').parent.path)
          '$currentPath/$from',
      ]);
      if (why != null) {
        fail('could not move $from to $to: $why, so nothing was moved.');
      }
    }
  }

  // The pairs asked for: the parts that go along are listed below.
  final what = named == 1
      ? '${moves.first.$1} to ${moves.first.$2}'
      : _plural(named, 'path');
  stdout.writeln('┏━━ Moving $what'
      '${dryRun ? ' (dry run — no files will be written)' : ''}');
  if (!dryRun) {
    final done = <(FileSystemEntity, String)>[];
    // The folders made for each <to>, in the order made: a refusal removes
    // them too, or a later move to one of them is refused as existing (#240).
    final made = <Directory>[];
    for (final (from, to, folder) in moves) {
      final source = '$currentPath/$from';
      try {
        final target = File('$currentPath/$to');
        made.addAll([
          for (var dir = target.parent; !dir.existsSync(); dir = dir.parent)
            dir,
        ].reversed);
        target.parent.createSync(recursive: true);
        final entity = folder ? Directory(source) : File(source);
        done.add((entity.renameSync(target.path), source));
      } on FileSystemException catch (e) {
        // The renames before it go back, so a refusal still moves nothing.
        for (final (entity, home) in done.reversed) {
          entity.renameSync(home);
        }
        for (final dir in made.reversed) {
          if (dir.existsSync()) dir.deleteSync();
        }
        fail('could not move $from to $to: '
            '${e.osError?.message ?? e.message}');
      }
    }
    // The folders the move emptied go, up to the project root (#283). One
    // that holds anything is refused by deleteSync, and the climb stops.
    for (final (from, _, _) in moves) {
      final dirs = from.split('/')..removeLast();
      for (; dirs.isNotEmpty; dirs.removeLast()) {
        try {
          Directory('$currentPath/${dirs.join('/')}').deleteSync();
        } on FileSystemException {
          break;
        }
      }
    }
  }

  final diffs = StringBuffer();
  final rewritten = <String>[];
  var failed = 0;
  // The moved files last: a rename with no hunk under it, followed by another
  // file's `---` line, reads to `patch` as that file's rename.
  for (final at in [
    ...changes.keys.where((at) => !back.containsKey(at)).toList()..sort(),
    ...changes.keys.where(back.containsKey).toList()..sort(),
  ]) {
    final change = changes[at]!;
    final diff = showDiff
        ? unifiedDiff('${change.mark}${change.before}',
            '${change.mark}${change.after}', change.path,
            renamedTo: at)
        : null;
    if (diff != null) diffs.write(diff);
    // Before the rewrite: when that fails, the file has still moved.
    if (back.containsKey(at)) {
      _add('moved', {
        'from': change.path,
        'to': at,
        if (diff != null) 'diff': diff,
      });
    }
    try {
      if (!dryRun && change.after != change.before) {
        files.rewrite(File('$currentPath/$at'), change.after);
      }
      if (!back.containsKey(at)) {
        rewritten.add(at);
        _add('changed', {'path': at, if (diff != null) 'diff': diff});
      }
    } on FileSystemException catch (e) {
      _error('could not write $at: '
          '${e.osError?.message ?? e.message}');
      failed++;
    }
  }
  for (final MapEntry(key: from, value: to) in along.entries) {
    final diff = showDiff ? unifiedDiff('', '', from, renamedTo: to) : null;
    if (diff != null) diffs.write(diff);
    _add('moved', {'from': from, 'to': to, if (diff != null) 'diff': diff});
  }

  final success = '✔'.green();
  final lines = [
    if (moves.length > 1)
      for (final (from, to, _) in moves)
        '${dryRun ? 'Would move' : 'Moved'} $from to $to',
    for (final at in rewritten) '${dryRun ? 'Would rewrite' : 'Rewrote'} $at',
  ];
  for (final (i, line) in lines.indexed) {
    stdout.writeln('┃  ${i == lines.length - 1 ? '┗' : '┣'}━━ $success $line');
  }
  stdout.writeln('┗━━ $success ${dryRun ? 'Would move' : 'Moved'} $what and '
      '${dryRun ? 'rewrite' : 'rewrote'} '
      '${_plural(rewritten.length, 'file')} that '
      '${rewritten.length == 1 ? 'points' : 'point'} at '
      '${named == 1 ? 'it' : 'them'}');
  stdout.write(diffs);

  if (failed > 0) {
    stderr.writeln('\n🚨 $failed file(s) could not be written.');
    return 1;
  }
  return 0;
}

/// What stops a file from being put at the new path [to], read without writing:
/// a file where it needs a folder, or a folder no one may write to, one of
/// [others] included. Null when nothing does. Windows' read-only attribute
/// does not stop it, so there only the first is looked for.
String? _blocked(String currentPath, String to,
    [List<String> others = const []]) {
  var above = File('$currentPath/$to').parent;
  while (
      FileSystemEntity.typeSync(above.path) == FileSystemEntityType.notFound) {
    above = above.parent;
  }
  if (!FileSystemEntity.isDirectorySync(above.path)) {
    return '${_relative(currentPath, above.path)} is not a folder';
  }
  if (Platform.isWindows) return null;
  for (final dir in [...others, above.path]) {
    if ((FileStat.statSync(dir).mode & 0x92) == 0) {
      final name = _relative(currentPath, dir);
      return '${name.isEmpty ? '.' : name} cannot be written';
    }
  }
  return null;
}

/// The import cycles and the breaks of [forbiddenImports] in the graph [after]
/// a change that the graph [before] it did not have, one sentence each. [old]
/// gives the path a file had, and [what] names the change.
List<String> _addedProblems(
  ImportGraph before,
  ImportGraph after,
  List<ForbiddenImport> forbiddenImports, {
  required String Function(String path) old,
  required String what,
}) {
  final rules = [for (final rule in forbiddenImports) rule.compile()];
  String key(Iterable<String> group) =>
      (group.toSet().toList()..sort()).join('\n');
  final cycles = {for (final group in before.cycles()) key(group)};
  final forbidden = {for (final (a, b) in before.forbidden(rules)) '$a\n$b'};
  return [
    for (final group in after.cycles())
      if (!cycles.contains(key(group.map(old))))
        'after the $what, ${[
          ...after.cycleWalk(group),
          group.first
        ].join(' → ')} would be an import cycle.',
    for (final (a, b) in after.forbidden(rules))
      if (!forbidden.contains('${old(a)}\n${old(b)}'))
        'after the $what, $a → $b would break a forbidden_imports rule.',
  ];
}

/// `--extract` (#312): moves the top-level declaration [query] names, picked
/// by the rule `--uses` follows (#403), to the new file [toArg], with the
/// imports it needs. Each file that used the name through the one it was in
/// imports the new file too, and each barrel that passed the name on exports
/// it. Then sorts what it touched, as [_move] does. Returns the exit code.
///
/// Everything is read and decided before the first write, `dart fix` included,
/// which looks for the unused imports in a folder of its own, and a write that
/// fails puts back the ones before it. A cycle or a [forbiddenImports] break
/// the new file adds is a warning: the code still compiles, and the import
/// graph is not what was asked about.
int _extract(
  String currentPath,
  String packageName,
  String query,
  String toArg, {
  required List<String> includeFiles,
  required List<String> members,
  required Map<String, File> runFiles,
  required List<RegExp> ignoreMatchers,
  required List<ForbiddenImport> forbiddenImports,
  required int featureDepth,
  required bool? package,
  required ({sort.ImportSortData result, String output})? Function(
    String filePath,
    String rawContent,
  ) sortContent,
  required bool dryRun,
  required bool showDiff,
}) {
  Never fail(String why) {
    _error(why);
    exit(1);
  }

  final name = _askedName(query, flag: '--extract');
  if (name == null) return 1;
  final to = files.projectRelative(currentPath, toArg, mustExist: false);
  if (to == null) {
    fail('--extract writes a file inside the project, and $toArg is outside '
        'it.');
  }
  if (!to.endsWith('.dart')) {
    fail('--extract writes a Dart file, and $to does not end in .dart.');
  }
  if (FileSystemEntity.typeSync('$currentPath/$to', followLinks: false) !=
      FileSystemEntityType.notFound) {
    fail('$to already exists, and --extract never writes over it.');
  }
  if (!files.reaches(currentPath, to)) {
    fail('$to goes through a link, a hidden folder or a package\'s build/, '
        'where no run looks for it, so --extract does not put a file there.');
  }

  final Map<String, File> scanned;
  try {
    scanned = _importers(currentPath, includeFiles, members);
  } on FileSystemException catch (e) {
    fail(_unlistable(currentPath, e));
  }
  final declared = <String, ({List<Declaration> declarations, bool isPart})>{};
  final read = _readGraph(currentPath, packageName, scanned, members,
      apps: true, declarations: declared);
  if (read == null) return 1;
  final (:graph, :directives, mains: _, :packages) = read;
  final importers = graph.importers;
  final found = _oneLibrary(currentPath, packageName, query, name,
      graph: graph,
      declared: declared,
      featureDepth: featureDepth,
      flag: '--extract',
      then: ' $to');
  if (found == null) return 1;
  final (file, declaration) = found;
  final source = _libraryOf(file, declared, importers);

  // Each file to write -> the bytes and the text it has, and the new text.
  final changes = <String, ({List<int> bytes, String before, String after})>{};
  ({List<int> bytes, String text}) load(String path) {
    try {
      final bytes = File('$currentPath/$path').readAsBytesSync();
      return (bytes: bytes, text: utf8.decode(bytes));
    } on FileSystemException catch (e) {
      fail('could not read $path: ${e.osError?.message ?? e.message}');
    } on FormatException catch (e) {
      fail('could not read $path: ${e.message}');
    }
  }

  final (:bytes, :text) = load(source);
  final eol = text.contains('\r\n') ? '\r\n' : '\n';
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  if (declared[source]!.isPart || sort.partUris(lines).isNotEmpty) {
    fail('$source has a part, and --extract only takes a declaration from a '
        'file with none: the parts may use it, or share its private names.');
  }
  if (sort.isGenerated(lines)) {
    fail('$source is generated: its generator would write $name back.');
  }
  // Its importers would name a package their pubspec does not depend on.
  final names = <String, String?>{};
  final home =
      _owningPackage(currentPath, '$currentPath/$source', packageName, names);
  final away =
      _owningPackage(currentPath, '$currentPath/$to', packageName, names);
  if (home.root != away.root) {
    fail('$source is in package ${home.name}, and $to would be in package '
        '${away.name}. --extract does not move code across packages.');
  }
  final (:taken, :rest, :refusal) = extractDeclaration(lines, name);
  if (refusal != null) fail('$source $refusal.');

  // The import a file writes to reach another, between the two halves.
  String link(String from, String target) =>
      _importLine(from, target,
          directives: directives,
          graph: graph,
          packageName: packageName,
          package: package) ??
      (fail('$target is outside every lib/, so no import in $from, under '
          'lib/, reaches it.'));

  // What a file declares wins over what it imports. Between the two halves it
  // is an import too, so another import that gives the same name hides it. One
  // of a `dart:` declaration loses to any other, so none is looked for there.
  final libraries = _libraryFolders(
      currentPath, packageName, packages, _packageConfig(home.root).dirs);
  String? resolve(String from, String uri) =>
      resolveLibrary(uri, from: from, packages: libraries, sdk: const {});
  List<String> hide(List<String> lines, String name, {bool imports = true}) =>
      sort.hideName(lines, name, imports: imports, (uri) {
        final from = '$currentPath/$source';
        final library = resolve(from, uri);
        final found = library == null
            ? null
            : _libraryReader.reach(library, name, resolve);
        return found != null && found.file != from;
      });

  // The new file: the imports the declaration uses, then the declaration.
  final needed = neededFrom(rest, taken);
  final copied = _usedImports(currentPath, home.root, packageName, packages,
      source: source,
      imports: [
        for (final directive in sort.importDirectives(lines))
          needed
              .where((name) => sort.mentions(taken, name, {null}).isNotEmpty)
              .fold(directive, hide),
      ],
      taken: taken,
      needed: needed);
  if (copied == null) return 1;
  final head = sort.rewriteForMoves(
    [for (final directive in copied.imports) ...directive],
    file: source,
    moves: {source: to},
    packageName: packageName,
    packages: packages,
    unreachable: (target) => fail('$name uses $target, which is outside every '
        'lib/, and no import in $to, under lib/, reaches it.'),
  );
  if (copied.source) head.add(link(to, source));
  final created = [...head, if (head.isNotEmpty) '', ...taken, ''].join(eol);

  // An extension is used by its members, with no mention of its name.
  final unnamed = declaration.kind == 'extension';
  if (unnamed) {
    _warn('$name is an extension, and a file that only calls its members does '
        'not name it, so each file that got it from $source imports $to, used '
        'or not.');
  }
  final mentioned = sort.mentions(rest, name, {null}).isNotEmpty;
  final left = hide(rest, name, imports: mentioned);
  changes[source] = (
    bytes: bytes,
    before: text,
    after: (unnamed || mentioned
            ? sort.addImports(left, [link(source, to)])
            : left)
        .join(eol),
  );
  _sayUnreadable();

  // The other files of each library that gets the name: its parts.
  final parts = <String, List<String>>{};
  for (final part in declared.keys) {
    final library = _libraryOf(part, declared, importers);
    if (library != part) (parts[library] ??= []).add(part);
  }
  for (final other in [...?importers[source]]..sort()) {
    if (other == source) continue;
    final before = _lines(currentPath, other);
    if (before == null) fail('could not read $other.');
    final library = [other, ...?parts[other]];
    // A library that declares the name means its own.
    final own = library
        .any((path) => declared[path]!.declarations.any((d) => d.name == name));
    String? target(String uri) {
      if (resolveUri(uri,
              from: other, packageName: packageName, packages: packages) !=
          source) {
        return null;
      }
      return sort.importUri(other, to,
              packageName: packageName,
              packages: packages,
              package: uri.startsWith('package:')) ??
          (fail('$to is outside every lib/, so no import in $other, under '
              'lib/, reaches it.'));
    }

    List<String> follow(List<String> lines) => sort.followExtracted(
          lines,
          name,
          target: target,
          uses: (prefix) =>
              unnamed ||
              (prefix != null || !own) &&
                  library.any((path) => sort.mentions(
                      _lines(currentPath, path) ?? const [],
                      name,
                      {prefix}).isNotEmpty),
          refuse: (line, kind) => fail('$other:$line reaches $source with a '
              '$kind directive, and --extract does not write a second one. '
              'Move $name by hand.'),
        );
    // Read leniently first: a Latin-1 comment in a file that does not change
    // must not stop the run.
    if (follow(before).join('\n') == before.join('\n')) continue;
    final (:bytes, :text) = load(other);
    changes[other] = (
      bytes: bytes,
      before: text,
      after: follow(text.split('\n')).join('\n'),
    );
  }

  // Sorted as the run sorts each one, the new file when a run would find it.
  String tidy(String path, String text, {required bool sorts}) {
    final sorted = sorts ? sortContent('$currentPath/$path', text) : null;
    return sorted != null && sorted.result.updated ? sorted.output : text;
  }

  final sortable = {
    for (final path in runFiles.keys) _relative(currentPath, path),
  };
  final writes = {
    to: (
      bytes: null as List<int>?,
      before: '',
      after: tidy(to, created,
          sorts: files.walks(currentPath, to,
                  includeFiles: includeFiles, members: members) &&
              !ignoreMatchers.any((m) => m.hasMatch('/$to'))),
    ),
    for (final MapEntry(key: path, value: (:bytes, :before, :after))
        in changes.entries)
      path: (
        bytes: bytes,
        before: before,
        after: tidy(path, after, sorts: sortable.contains(path)),
      ),
  };

  _addedProblems(
    graph,
    ImportGraph.build({
      ...directives,
      for (final MapEntry(key: path, value: change) in writes.entries)
        path: sort.directiveUris(const LineSplitter().convert(change.after)),
    }, packageName, packages: packages),
    forbiddenImports,
    old: (path) => path == to ? source : path,
    what: 'extraction',
  ).forEach(_warn);

  // Every file to rewrite is opened for writing first, which writes nothing, so
  // a dry run refuses what the run would.
  for (final path in changes.keys) {
    try {
      File('$currentPath/$path').openSync(mode: FileMode.append).closeSync();
    } on FileSystemException catch (e) {
      fail('could not write $path: ${e.osError?.message ?? e.message}, so '
          'nothing was written.');
    }
  }
  if (dryRun) {
    if (_blocked(currentPath, to) case final why?) {
      fail('could not write $to: $why, so nothing was written.');
    }
  } else {
    _writeAll(currentPath, {
      for (final MapEntry(key: path, value: change) in writes.entries)
        path: (before: change.bytes, after: change.after),
    });
  }

  _json?['extract'] = {
    'name': name,
    'kind': declaration.kind,
    'from': source,
    'line': declaration.line,
    'to': to,
  };
  stdout.writeln('┏━━ Extracting $name from $source to $to'
      '${dryRun ? ' (dry run — no files will be written)' : ''}');
  final success = '✔'.green();
  final diffs = StringBuffer();
  for (final (i, MapEntry(key: path, value: change))
      in writes.entries.indexed) {
    final mark = files.byteOrderMark(change.bytes ?? const []);
    final diff = showDiff
        ? unifiedDiff('$mark${change.before}', '$mark${change.after}', path,
            isNew: path == to)
        : null;
    if (diff != null) diffs.write(diff);
    _add('changed', {'path': path, if (diff != null) 'diff': diff});
    final verb = path == to
        ? (dryRun ? 'Would create' : 'Created')
        : (dryRun ? 'Would rewrite' : 'Rewrote');
    stdout.writeln('┃  ${i == writes.length - 1 ? '┗' : '┣'}━━ $success $verb '
        '$path');
  }
  stdout.writeln('┗━━ $success ${dryRun ? 'Would extract' : 'Extracted'} $name '
      'to $to and ${dryRun ? 'rewrite' : 'rewrote'} '
      '${_plural(changes.length, 'file')}');
  stdout.write(diffs);
  return 0;
}

/// The folder the `package:` URIs of each package start in, by its name: the
/// [resolved] ones of the package config, and the project's own [packages].
Map<String, String> _libraryFolders(
  String currentPath,
  String packageName,
  Map<String, String> packages,
  Map<String, String>? resolved,
) =>
    {
      ...?resolved,
      for (final MapEntry(key: dir, value: name) in packages.entries)
        name: '$currentPath/${dir.isEmpty ? '' : '$dir/'}lib',
      packageName: '$currentPath/lib',
    };

/// Which of the [imports] of the file [source] the lines [taken] out of it use,
/// and whether they use [source] itself, which [needed] names what they may
/// take from. Null once an error says why nothing answered.
///
/// `dart fix` answers, as for `--remove-unused`. It reads files, and nothing of
/// the project may change yet, so it gets a temporary folder with [taken] under
/// the same imports, aimed at the project's files, and the project's package
/// config. An import it cannot resolve stays.
({List<List<String>> imports, bool source})? _usedImports(
  String currentPath,
  String packageRoot,
  String packageName,
  Map<String, String> packages, {
  required String source,
  required List<List<String>> imports,
  required List<String> taken,
  required List<String> needed,
}) {
  if (imports.isEmpty && needed.isEmpty) return (imports: [], source: false);
  // Not a relative path: from the temporary folder it would reach nothing.
  String absolute(String target) {
    final uri = sort.importUri(source, target,
        packageName: packageName, packages: packages, package: true);
    return uri != null && uri.startsWith('package:')
        ? uri
        : sort.quotable('${Uri.file('$currentPath/$target')}');
  }

  final resolved = _packageConfig(packageRoot).dirs;
  if (resolved == null &&
      imports.expand(sort.directiveUris).any((uri) =>
          uri.startsWith('package:') &&
          resolveUri(uri,
                  from: source, packageName: packageName, packages: packages) ==
              null)) {
    _warn('there is no .dart_tool/package_config.json to read, so every '
        'package import of $source was copied, used or not: run `dart pub '
        'get`, then --remove-unused.');
  }
  String read(List<String> directive) =>
      sort.directiveSources(directive).single.source;
  final probes = [
    for (final directive in imports)
      read(sort.rewriteUris(directive, (uri) {
        final target = resolveUri(uri,
            from: source, packageName: packageName, packages: packages);
        return target == null ? null : absolute(target);
      })),
    if (needed.isNotEmpty)
      read(["import '${absolute(source)}' show ${needed.join(', ')};"]),
  ];

  final folder = Directory.systemTemp.createTempSync('tidy_imports_extract');
  final Set<String> left;
  try {
    File('${folder.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final MapEntry(key: name, value: dir)
              in _libraryFolders(currentPath, packageName, packages, resolved)
                  .entries)
            {'name': name, 'rootUri': '${Uri.directory(dir)}'},
        ],
      }));
    // Or the analyzer reads one above the temporary folder.
    File('${folder.path}/analysis_options.yaml').writeAsStringSync('');
    final file = File('${folder.path}/extracted.dart')
      ..writeAsStringSync([...probes, '', ...taken, ''].join('\n'));
    if (_removeUnusedImports(folder.path, readOnly: false, quiet: true)
            .exitCode !=
        0) {
      return null;
    }
    left = {
      for (final directive in sort.directiveSources(file.readAsLinesSync()))
        directive.source,
    };
  } on FileSystemException catch (e) {
    _error('could not write to the temporary folder: '
        '${e.osError?.message ?? e.message}');
    return null;
  } finally {
    folder.deleteSync(recursive: true);
  }
  return (
    imports: [
      for (final (i, directive) in imports.indexed)
        if (left.contains(probes[i])) directive,
    ],
    source: needed.isNotEmpty && left.contains(probes.last),
  );
}

/// Writes the `after` of each of [writes], by its path, all of them or none: a
/// write that fails puts back the `before` of those done, removes a file that
/// had none and the folders made for it, and ends the run.
void _writeAll(
  String currentPath,
  Map<String, ({List<int>? before, String after})> writes,
) {
  final made = <Directory>[];
  final done = <String>[];
  for (final MapEntry(key: path, value: (:before, :after)) in writes.entries) {
    final file = File('$currentPath/$path');
    try {
      if (before != null) {
        files.rewrite(file, after);
      } else {
        made.addAll([
          for (var dir = file.parent; !dir.existsSync(); dir = dir.parent) dir,
        ].reversed);
        file.parent.createSync(recursive: true);
        // Listed before the write, which may leave half a file.
        done.add(path);
        file.writeAsStringSync(after);
      }
      if (before != null) done.add(path);
    } on FileSystemException catch (e) {
      for (final path in done.reversed) {
        final file = File('$currentPath/$path');
        try {
          final before = writes[path]!.before;
          if (before != null) {
            file.writeAsBytesSync(before);
          } else if (file.existsSync()) {
            file.deleteSync();
          }
        } on FileSystemException {
          _error('could not put $path back as it was.');
        }
      }
      for (final dir in made.reversed) {
        if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
      }
      _error('could not write $path: ${e.osError?.message ?? e.message}, so '
          'nothing was written.');
      exit(1);
    }
  }
}

/// The `<from> <to>` pairs `--moves` reads from the file at [arg], or from
/// stdin for `-`: one pair a line, split on spaces, with blank lines and `#`
/// comments skipped (#140). A line `--report` prints,
/// `┃ dart run tidy_imports --move <from> <to>`, is read as its pair (#285).
///
/// shortcut: a path with a space in it cannot be written; read quoted paths
/// when someone needs one.
List<(String, String)> _readMoves(String arg) {
  final name = arg == '-' ? 'stdin' : arg;
  final List<String> lines;
  try {
    lines = arg == '-'
        ? [
            // UTF-8, as a file is read, whatever the console's code page.
            for (var line = stdin.readLineSync(encoding: utf8);
                line != null;
                line = stdin.readLineSync(encoding: utf8))
              line,
          ]
        : File(arg).readAsLinesSync();
  } on FileSystemException catch (e) {
    _error('could not read $name: ${e.osError?.message ?? e.message}');
    exit(1);
  } on FormatException catch (e) {
    // stdin that is not UTF-8 (#284); a file's is a FileSystemException.
    _error('could not read $name: ${e.message}');
    exit(1);
  }
  final pairs = <(String, String)>[];
  final printed = RegExp(r'^[\s┃]*(?:dart run tidy_imports --move(?=\s))?');
  for (final (index, line) in lines.indexed) {
    final words = line
        .replaceFirst(printed, '')
        .trim()
        .split(RegExp(r'\s+'))
        .takeWhile((word) => !word.startsWith('#'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) continue;
    if (words.length != 2) {
      _error('$name:${index + 1} holds ${_plural(words.length, 'word')}, and a '
          '--moves line holds two paths split by spaces, <from> <to>: '
          '${words.join(' ')}');
      exit(1);
    }
    pairs.add((words.first, words.last));
  }
  if (pairs.isEmpty) {
    _error('$name holds no move, so --moves has nothing to do.');
    exit(1);
  }
  return pairs;
}

/// Says whether the configuration agrees with the lints in force, and with
/// `dart format`, and — under [apply] — writes the keys that make it agree.
///
/// Returns the exit code: 1 under [failOnFindings] while a conflict or a fight
/// is left standing, 0 otherwise.
///
/// Every flag in this tool used to be something the user had to know to look
/// for: `--flat` exists because of `directives_ordering`, and nothing said so
/// to someone who had that lint on. This reads `analysis_options.yaml` — the
/// nearest one, as the analyzer does, following its `include:` chain — and
/// says it.
int _doctor(
  String currentPath,
  TidyConfig config,
  YamlMap pubspec, {
  required bool apply,
  required bool readOnly,
  required bool failOnFindings,
}) {
  final options = _findUp(currentPath, 'analysis_options.yaml');
  final packageDirs = _packageDirs(currentPath);
  final lints = options == null
      ? const LintState({})
      : readLints(
          files.toPosix(options.path),
          read: (path) {
            try {
              final file = File(path);
              return file.existsSync() ? file.readAsStringSync() : null;
            } on FileSystemException {
              return null;
            }
          },
          packageDir: (name) => packageDirs[name],
        );

  // `dart format` styles a package by its language version, the lower bound
  // of `environment: sdk:`, not by the SDK it runs on (#43).
  final environment = pubspec['environment'];
  final sdk = environment is YamlMap ? environment['sdk'] : null;
  final findings = diagnose(
    lints,
    config,
    // The lower bound wherever it is written: `<4.0.0 >=3.13.0` is valid too,
    // so the upper bound is dropped before the operators are (#53).
    formatterSeparates: _formatterSeparates(sdk is String
        ? sdk
            .replaceAll(RegExp(r'<=?\s*\S+'), '')
            .replaceFirst(RegExp(r'^[\^>=\s]+'), '')
        : Platform.version),
  );

  // An analysis_options.yaml above the project is shown whole, not cut short.
  final shown = options == null
      ? 'analysis_options.yaml'
      : files
          .toPosix(options.path)
          .replaceFirst('${files.toPosix(currentPath)}/', '');
  stdout.writeln('┏━━ Checking the tidy_imports configuration against $shown');

  if (options == null) {
    stdout.writeln('┃  • No analysis_options.yaml here or above — no lint to '
        'agree with');
  } else {
    final inForce = importLints.where(lints.has).toList();
    // Rules in a file it could not read are unknown, not off (#341).
    if (inForce.isNotEmpty || lints.complete) {
      stdout.writeln(inForce.isEmpty
          ? '┃  ${'✔'.green()} None of ${importLints.join(', ')} is on'
          : '┃  Lints that read imports: ${inForce.join(', ')}');
    }
  }
  for (final problem in lints.problems) {
    _say('${'!'.yellow()} $problem');
    _add('warnings', problem);
  }

  // What the configuration reads as now, for each key a fix sets.
  Object? found(String key) => switch (key) {
        'flat' => config.flat,
        'sort_exports' => config.sortExports,
        'relative_imports' => config.relativeImports,
        'package_imports' => config.packageImports,
        'blank_lines' => !config.noBlankLines,
        'separate_relative_imports' => config.separateRelativeImports,
        _ => null,
      };
  for (final finding in findings) {
    final mark = switch (finding.kind) {
      FindingKind.conflict || FindingKind.fight => '✖'.red(),
      FindingKind.suggestion => '!'.yellow(),
      FindingKind.note => '•',
    };
    _say('$mark ${finding.message}');
    if (finding.fix.isNotEmpty) {
      stdout.writeln('┃      → ${_describe(finding.fix)}');
    }

    // In the document: a note is a warning, a conflict a mismatch with no key
    // of ours to settle it, and a fix one mismatch per key it changes.
    final kind = finding.kind.name;
    if (finding.kind == FindingKind.note) _add('warnings', finding.message);
    if (finding.kind == FindingKind.conflict) {
      _add('mismatches', {
        'key': null,
        'found': null,
        'want': null,
        'fixable': false,
        'kind': kind,
        'message': finding.message,
      });
    }
    for (final MapEntry(:key, :value) in finding.fix.entries) {
      if (found(key) == value) continue;
      _add('mismatches', {
        'key': key,
        'found': found(key),
        'want': value,
        'fixable': true,
        'kind': kind,
        'message': finding.message,
      });
    }
  }

  int count(FindingKind kind) => findings.where((f) => f.kind == kind).length;
  final conflicts = count(FindingKind.conflict);
  final fights = count(FindingKind.fight);
  final suggestions = count(FindingKind.suggestion);
  final tally = [
    if (conflicts > 0) _plural(conflicts, 'conflict'),
    if (fights > 0) _plural(fights, 'fight'),
    if (suggestions > 0) _plural(suggestions, 'suggestion'),
    if (!lints.complete) 'lints it could not read',
  ];
  stdout.writeln(tally.isEmpty
      ? '┗━━ ${'✔'.green()} Nothing to change'
      : '┗━━ ${conflicts + fights > 0 ? '✖'.red() : '!'.yellow()} '
          '${tally.join(', ')}');

  final fixes = fixesOf(findings);
  var fixed = false;
  if (fixes.isNotEmpty) {
    final (:target, :name, :standalone) = _configFile(currentPath);
    if (apply) {
      fixed = _applyFixes(target, name, fixes,
          standalone: standalone, readOnly: readOnly);
    } else {
      final where = standalone ? name : 'the tidy_imports: block of $name';
      stdout.writeln('\nAdd to $where — or run again with --apply:\n');
      stdout.writeln(_snippet(fixes, wrapped: !standalone));
    }
  }

  final standing = conflicts + (fixed ? 0 : fights) + (lints.complete ? 0 : 1);
  if (failOnFindings && standing > 0) {
    stderr.writeln('\n🚨 ${_plural(standing, 'problem')} between the '
        'configuration and the toolchain. Failing because --exit-if-changed '
        'was passed.');
    return 1;
  }
  return 0;
}

/// The file --apply writes the options into: tidy_imports.yaml when there
/// is one, else pubspec.yaml.
({File target, String name, bool standalone}) _configFile(String currentPath) {
  final standaloneFile = File('$currentPath/tidy_imports.yaml');
  final standalone = standaloneFile.existsSync();
  return (
    target: standalone ? standaloneFile : File('$currentPath/pubspec.yaml'),
    name: standalone ? 'tidy_imports.yaml' : 'pubspec.yaml',
    standalone: standalone,
  );
}

/// Writes [fixes] into [target], or says why it did not. Returns whether the
/// file now says what [fixes] says.
bool _applyFixes(
  File target,
  String name,
  Map<String, Object> fixes, {
  required bool standalone,
  required bool readOnly,
}) =>
    _editConfig(
      target,
      name,
      what: _describe(fixes),
      snippet: _snippet(fixes, wrapped: !standalone),
      edit: (text) => setConfigKeys(text, fixes, standalone: standalone),
      says: (_, edited) {
        final options = _options(edited, standalone: standalone);
        return options != null &&
            fixes.entries.every((entry) => options[entry.key] == entry.value);
      },
      readOnly: readOnly,
    );

/// Writes the [edit] of [target] — [what], for the messages — or says why it
/// did not, and returns whether it did.
///
/// The edit is checked before it is written: [says] reads the original text
/// and the new one, parsed back, and must find what was meant. A line editor
/// that guessed wrong on a hand-written file must cost a [snippet] to paste,
/// never a pubspec.
bool _editConfig(
  File target,
  String name, {
  required String what,
  required String snippet,
  required String? Function(String text) edit,
  required bool Function(String original, String edited) says,
  required bool readOnly,
}) {
  final String original;
  try {
    original = target.readAsStringSync();
  } on FileSystemException catch (e) {
    _error('could not read $name: '
        '${e.osError?.message ?? e.message}');
    exit(1);
  }

  final edited = edit(original);
  if (edited == null || !says(original, edited)) {
    stdout.writeln('\n${'!'.yellow()} $name is laid out in a way --apply '
        'will not edit by guesswork. Add this by hand:\n');
    stdout.writeln(snippet);
    _add(
        'warnings',
        '$name is laid out in a way --apply will not edit by '
            'guesswork. Add $what by hand.');
    return false;
  }

  if (readOnly) {
    stdout.writeln('\n• Would write $what to $name '
        '(read-only run — nothing written)');
    _add('changed', {'path': name});
    return false;
  }
  try {
    files.rewrite(target, edited);
  } on FileSystemException catch (e) {
    _error('could not write $name: '
        '${e.osError?.message ?? e.message}');
    exit(1);
  }
  stdout.writeln('\n${'✔'.green()} Wrote $what to $name');
  _add('changed', {'path': name});
  return true;
}

/// The tidy_imports options [text] holds, or null when it does not parse or
/// holds none.
YamlMap? _options(String text, {required bool standalone}) {
  try {
    final document = loadYaml(text);
    if (document is! YamlMap) return null;
    final wrapped = document['tidy_imports'];
    final block = standalone && !(document.length == 1 && wrapped is YamlMap)
        ? document
        : wrapped;
    return block is YamlMap ? block : null;
  } on Object {
    return null;
  }
}

/// `flat: true, sort_exports: true`.
String _describe(Map<String, Object> fixes) =>
    fixes.entries.map((e) => '${e.key}: ${e.value}').join(', ');

/// [fixes] as YAML to paste.
String _snippet(Map<String, Object> fixes, {required bool wrapped}) => [
      if (wrapped) 'tidy_imports:',
      for (final entry in fixes.entries)
        '${wrapped ? '  ' : ''}${entry.key}: ${entry.value}',
    ].join('\n');

String _plural(int count, String noun) =>
    '$count $noun${count == 1 ? '' : 's'}';

/// Prints [text] under the report's left rule, wrapped so a sentence stays
/// readable in an 80-column terminal.
void _say(String text) {
  const width = 72;
  var line = '';
  var first = true;
  for (final word in text.split(' ')) {
    if (line.isNotEmpty && line.length + 1 + word.length > width) {
      stdout.writeln('┃  ${first ? '' : '  '}$line');
      first = false;
      line = word;
    } else {
      line = line.isEmpty ? word : '$line $word';
    }
  }
  if (line.isNotEmpty) stdout.writeln('┃  ${first ? '' : '  '}$line');
}

/// Whether `dart format` at language [version] (`3.13.1 (stable) …`, or a
/// constraint's lower bound) writes a blank line between `package:` and
/// relative imports on its own.
bool _formatterSeparates(String version) {
  final match = RegExp(r'^(\d+)\.(\d+)').firstMatch(version);
  if (match == null) return false;
  final major = int.parse(match.group(1)!);
  final minor = int.parse(match.group(2)!);
  return major > 3 || (major == 3 && minor >= 13);
}

/// The nearest [relative] file at [start] or above it, the way the analyzer
/// finds `analysis_options.yaml` and pub finds a workspace's package config.
File? _findUp(String start, String relative) {
  var dir = Directory(start).absolute;
  while (true) {
    final file = File('${dir.path}/$relative');
    if (file.existsSync()) return file;
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

/// Every resolved package, as name -> the directory its `package:` URIs start
/// in, read from the nearest `.dart_tool/package_config.json`. Empty when
/// there is none — `dart pub get` has not run — or it does not parse.
Map<String, String> _packageDirs(String currentPath) =>
    _packageConfig(currentPath).dirs ?? const {};

/// The packages of the nearest `.dart_tool/package_config.json`, and whether
/// there is one: no dirs with a file means one that does not parse (#313).
({bool exists, Map<String, String>? dirs}) _packageConfig(String currentPath) {
  final configFile = _findUp(currentPath, '.dart_tool/package_config.json');
  if (configFile == null) return (exists: false, dirs: null);
  try {
    return (
      exists: true,
      dirs: packageDirs(
        configFile.readAsStringSync(),
        Uri.directory(configFile.parent.path, windows: Platform.isWindows),
        windows: Platform.isWindows,
      ),
    );
  } on FileSystemException {
    return (exists: true, dirs: null);
  } on FormatException {
    // Not UTF-8.
    return (exists: true, dirs: null);
  }
}

/// The names the Dart SDK and the packages declare, for `--find` and
/// `--add-missing` (#313). Each [libraries] entry is one file a name can be
/// asked of, in the order the answers come in: the SDK's, then the direct
/// dependencies' and then the transitive ones'. [resolve] reads a URI in one
/// of them, and only ever to a file under a folder the package config or
/// the SDK points at.
class _Outside {
  _Outside(this.libraries, this.resolve);

  final List<_Library> libraries;
  final String? Function(String from, String uri) resolve;

  /// What each library or package declares [name] through, one [_Hit] each.
  /// The libraries that reach the name from one package are one hit, the
  /// library [pickLibrary] names its URI, and the others its `exportedBy`.
  List<_Hit> lookup(String name) {
    final groups = <String, List<(_Library, String, Declaration)>>{};
    for (final library in libraries) {
      final found = _libraryReader.reach(library.path, name, resolve);
      if (found != null) {
        (groups[library.package ?? library.uri] ??= [])
            .add((library, found.file, found.declaration));
      }
    }
    _sayUnreadable();
    return [
      for (final group in groups.values)
        () {
          final package = group.first.$1.package;
          final uri = package == null
              ? group.first.$1.uri
              : pickLibrary(package, [for (final (l, _, _) in group) l.uri]);
          final (library, file, declaration) =
              group.firstWhere((hit) => hit.$1.uri == uri);
          return (
            source: library.source,
            package: package,
            uri: uri,
            path: library.path,
            declaredIn: file,
            declaration: declaration,
            exportedBy: [
              for (final (l, _, _) in group)
                if (l.uri != uri) l.uri,
            ],
          );
        }(),
    ];
  }
}

/// A file [_Outside] asks for names: a public library of the SDK or of a
/// package, with its `dart:` or `package:` [uri], where it is, the package
/// it is of (none for the SDK) and where that comes from: `sdk`,
/// `dependency` (one the pubspec lists) or `transitive`.
typedef _Library = ({String uri, String path, String? package, String source});

/// A name one library or package declares, as [_Outside.lookup] gives it.
typedef _Hit = ({
  String source,
  String? package,
  String uri,
  String path,
  String declaredIn,
  Declaration declaration,
  List<String> exportedBy,
});

/// The lines of the Dart file [path], decoded as [_readGraph] decodes them,
/// or null when it cannot be read.
List<String>? _readLibrary(String path) {
  try {
    return const LineSplitter().convert(
        utf8.decode(File(path).readAsBytesSync(), allowMalformed: true));
  } on FileSystemException {
    return null;
  }
}

/// What says [path] is the same file as last time: when it was modified and
/// its size. Null when it is not there.
Object? _stampOf(String path) {
  final stat = FileStat.statSync(path);
  return stat.type == FileSystemEntityType.notFound
      ? null
      : (stat.modified.millisecondsSinceEpoch, stat.size);
}

/// The reader of the SDK's and the packages' files, one for the whole run: a
/// server asks of it call after call, and a file it read stays read until it
/// changes (#313).
final _libraryReader = LibraryReader(read: _readLibrary, stamp: _stampOf);

/// Says each file [_libraryReader] could not read, once, and forgets it.
void _sayUnreadable() {
  for (final path in _libraryReader.unreadable) {
    _warn('could not read $path, so it was left out of the search.');
  }
  _libraryReader.unreadable.clear();
}

/// The `.dart` files under [lib] a package lets others import: those outside
/// every `src/` folder, listed without following a link, sorted (#313).
List<String> _publicLibraries(String lib) {
  final found = <String>[];
  void walk(String dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dir).listSync(followLinks: false);
    } on FileSystemException catch (e) {
      // A package nobody downloaded is no failure; one it may not list is.
      if (Directory(dir).existsSync()) {
        _warn('could not read $dir: ${e.osError?.message ?? e.message}');
      }
      return;
    }
    for (final entry in entries) {
      final path = files.toPosix(entry.path);
      final name = path.substring(path.lastIndexOf('/') + 1);
      if (entry is Directory) {
        if (name != 'src') walk(entry.path);
      } else if (entry is File && name.endsWith('.dart')) {
        found.add(path);
      }
    }
  }

  walk(lib);
  return found..sort();
}

/// The names in the `dependencies`, `dev_dependencies` and
/// `dependency_overrides` of [pubspec].
Set<String> _declaredDependencies(YamlMap pubspec) => {
      for (final section in const [
        'dependencies',
        'dev_dependencies',
        'dependency_overrides',
      ])
        if (pubspec[section] case final YamlMap map)
          ...map.keys.whereType<String>(),
    };

/// The pubspec in the folder [dir], empty when it cannot be read as one.
YamlMap _pubspecIn(String dir) {
  try {
    final pubspec = loadYaml(File('$dir/pubspec.yaml').readAsStringSync());
    return pubspec is YamlMap ? pubspec : YamlMap();
  } on Object {
    return YamlMap();
  }
}

/// What the SDK and the dependencies of the project declare, for [_Outside].
/// [projectPackages] is the project's packages by directory, as the graph has
/// them: those and the root's are the project, and every other package of the
/// package config is a dependency. Each is read from where the package config
/// and the SDK's `libraries.json` say, and nothing else (#313).
///
/// What cannot be read is said as a warning, and the search goes on without
/// it: no package config (`dart pub get` has not run), or none that parses,
/// leaves the packages out; an SDK with no `lib/libraries.json`, as a program
/// compiled with `dart compile exe` has beside it, leaves `dart:` out.
///
/// The direct dependencies are those the pubspec in the folder [owner] lists,
/// or, with none given, those any package of the project lists.
_Outside _dependencyIndex(
  String currentPath,
  Map<String, String> projectPackages, {
  String? owner,
}) {
  final libraries = <_Library>[];
  final folders = <String>[];
  final sdkPaths = <String, String>{};
  final packageLibs = <String, String>{};

  // The SDK: the one this runs on, or the folder a test names.
  final sdk = files.toPosix(Platform.environment['TIDY_IMPORTS_DART_SDK'] ??
      File(Platform.resolvedExecutable).parent.parent.path);
  ({Map<String, String> paths, List<String> answers})? sdkLibs;
  try {
    sdkLibs = sdkLibraries(File('$sdk/lib/libraries.json').readAsStringSync());
  } on FileSystemException {
    // Said below.
  }
  if (sdkLibs == null) {
    _warn('the Dart SDK at $sdk has no readable lib/libraries.json, so no '
        'dart: library was searched.');
  } else {
    folders.add('$sdk/lib');
    for (final MapEntry(:key, :value) in sdkLibs.paths.entries) {
      sdkPaths[key] = '$sdk/lib/$value';
    }
    for (final uri in sdkLibs.answers) {
      libraries.add((
        uri: uri,
        path: sdkPaths[uri]!,
        package: null,
        source: 'sdk',
      ));
    }
  }

  // The packages: every one but the project's own.
  final config = _packageConfig(currentPath);
  final dirs = config.dirs;
  if (dirs == null) {
    final what = config.exists
        ? 'the .dart_tool/package_config.json could not be read'
        : 'there is no .dart_tool/package_config.json';
    _warn('$what, so no dependency was searched: run `dart pub get` and try '
        'again.');
  } else {
    final project = projectPackages.values.toSet();
    final direct = {
      if (owner != null)
        ..._declaredDependencies(_pubspecIn(owner))
      else
        for (final dir in projectPackages.keys)
          ..._declaredDependencies(
              _pubspecIn(dir.isEmpty ? currentPath : '$currentPath/$dir')),
    };
    // Flutter's libraries export `dart:ui`, which is in the engine's package:
    // read through them, and never an answer itself, for nobody imports it.
    final engine = dirs['sky_engine'];
    if (engine != null) {
      sdkPaths['dart:ui'] = '$engine/ui/ui.dart';
      folders.add(engine);
    }
    final names = [
      for (final name in dirs.keys)
        if (!project.contains(name) && name != 'sky_engine') name,
    ]..sort();
    for (final name in names) {
      packageLibs[name] = dirs[name]!;
      folders.add(dirs[name]!);
    }
    for (final isDirect in [true, false]) {
      for (final name in names.where((n) => direct.contains(n) == isDirect)) {
        for (final path in _publicLibraries(dirs[name]!)) {
          libraries.add((
            uri: 'package:$name/${path.substring(dirs[name]!.length + 1)}',
            path: path,
            package: name,
            source: isDirect ? 'dependency' : 'transitive',
          ));
        }
      }
    }
  }
  _sayUnreadable();

  return _Outside(libraries, (from, uri) {
    final path = resolveLibrary(
      uri,
      from: from,
      packages: packageLibs,
      sdk: sdkPaths,
    );
    // A package may export a file of its own or another's, never one outside
    // the folders the package config and the SDK name (#313).
    return path != null && folders.any((folder) => path.startsWith('$folder/'))
        ? path
        : null;
  });
}

/// A tool `--mcp` serves: what it does, its arguments as JSON Schema
/// properties, which of them are required, whether it writes files, and the
/// command line its arguments make.
typedef _Tool = ({
  String description,
  Map<String, Object> properties,
  List<String> required,
  bool writes,
  List<String> Function(Map<Object?, Object?> arguments) args,
});

/// The tools of `--mcp` (#142), one per mode: each runs this program again
/// with `--format=json`, so its result is the document that mode prints, from
/// a fresh read of the config and the files. Positional arguments follow
/// `--`, so a path an agent passes is never read as a flag. `find_name` runs
/// in the server's own process instead (#313), with the same fresh read of
/// the config and the project.
final _tools = <String, _Tool>{
  'sort_imports': (
    description: 'Sort the imports of the given Dart files, or of the whole '
        'project when none is given, and write them. Returns the JSON '
        'document of the run: the files changed, the warnings and the errors. '
        '"files" holds regular expressions on the path (a path is one too); '
        'a tool that takes plain paths names them "paths".',
    properties: {
      'files': _pathsSchema('Dart files or regular expressions, from the '
          'project root. None sorts the whole project.'),
    },
    required: [],
    writes: true,
    args: (a) => ['--', ..._strings(a, 'files')],
  ),
  'check_imports': (
    description: 'Check that the imports of the given Dart files, or of the '
        'whole project, are sorted, and write nothing. Returns the JSON '
        'document of --exit-if-changed --diff: each file that needs sorting, '
        'with its diff. "ok" is false when one does. "files" holds regular '
        'expressions on the path, as in sort_imports.',
    properties: {
      'files': _pathsSchema('Dart files or regular expressions, from the '
          'project root. None checks the whole project.'),
    },
    required: [],
    writes: false,
    args: (a) => ['--exit-if-changed', '--diff', '--', ..._strings(a, 'files')],
  ),
  'import_report': (
    description: 'Read the project\'s import graph: import cycles, and under '
        '"cuts", at the index of each of "cycles", the imports that are '
        'cheapest to cut (null when it names none; past two features a cycle '
        'can remain, so call it again after the cut), imports a '
        'forbidden_imports rule forbids, files no entry point reaches, '
        'dependencies nothing imports or only tests import, the most imported '
        'files, how the features couple, and under "untested" the files in '
        'lib/ no test reaches. Writes nothing. Returns the JSON '
        'document of --report --short: "files", what each file imports, is '
        'left out, and a list past $shortReportLimit entries is cut. A cut '
        'list has its key plus "LeftOut" after it, with how many are "shown" '
        'of the "total": it is not the whole answer, so do not read a file '
        'missing from it as clean. Give "patterns" to ask about some files, '
        'or "full" for everything. "patterns" keeps the whole group of '
        '"cycles" a matching file is in, so that file may be past the cut of '
        'the group: only "full" lists every file of it. Given "since", it '
        'answers with "summary", whose counts include the findings the '
        'project already had, and "since", what a change did: the findings '
        '"new" since that git ref, and "fixed", and the "features" whose '
        'imports in or out it altered, before and after.',
    properties: {
      'patterns': _pathsSchema('Regular expressions on the path from the '
          'project root that narrow what is reported. None reports the whole '
          'project.'),
      'since': {
        'type': 'string',
        'description': 'A git ref: compare with the project at the commit it '
            'and HEAD share, uncommitted and untracked files included.',
      },
      'full': {
        'type': 'boolean',
        'description': 'The whole document of --report: "files" too, no list '
            'cut, and with "since" the findings the project already had. It '
            'grows with the project, to megabytes past a few thousand files. '
            'Default false.',
      },
      'feature_depth': _featureDepthSchema,
    },
    required: [],
    writes: false,
    args: (a) => [
          '--report',
          ...switch (a['full']) {
            null || false => const ['--short'],
            true => const <String>[],
            _ => throw const FormatException('"full" must be true or false.'),
          },
          if (_string(a, 'since') case final since?) '--since=$since',
          ..._featureDepth(a),
          '--',
          ..._strings(a, 'patterns'),
        ],
  ),
  'file_deps': (
    description: 'For each Dart file: the project files and packages it '
        'imports, the files that import it, the tests that reach it at any '
        'depth, and the import cycle it is in. The nearest first, with how '
        'far each file is in "distance". Use it before changing or '
        'deleting a file. Writes nothing. "paths" holds plain paths or '
        'package: URIs, not regular expressions.',
    properties: {
      'paths': _pathsSchema('Dart files, from the project root, or their '
          'package: URIs.'),
      'depth': {
        'type': ['integer', 'string'],
        'description': 'How many steps to follow imports and importers: a '
            'whole number, or "all". Default 1.',
      },
    },
    required: ['paths'],
    writes: false,
    args: (a) {
      final depth = switch (a['depth']) {
        final int depth => '$depth',
        final String depth => _noNul('depth', depth),
        null => null,
        _ => throw const FormatException(
            '"depth" must be a whole number or "all".'),
      };
      return [
        '--deps',
        if (depth != null) '--depth=$depth',
        '--',
        ..._strings(a, 'paths'),
      ];
    },
  ),
  'why': (
    description: 'The shortest chain of imports, exports and parts from one '
        'Dart file to another, or to any file of a folder, with the line and '
        'the directive of each step. Use it to find which import to cut for a '
        'forbidden import, a feature dependency or a cycle, instead of '
        'following imports file by file. An empty "chain" means the file does '
        'not reach the target. Writes nothing.',
    properties: {
      'from': {
        'type': 'string',
        'description': 'The Dart file the chain starts at, from the project '
            'root, or its package: URI.',
      },
      'to': {
        'type': 'string',
        'description': 'The Dart file or the folder the chain ends at, from '
            'the project root, such as lib/data/, or a package: URI.',
      },
    },
    required: ['from', 'to'],
    writes: false,
    args: (a) => [
          '--why',
          '--',
          _string(a, 'from', required: true)!,
          _string(a, 'to', required: true)!,
        ],
  ),
  'context': (
    description: 'The files worth reading before editing a Dart file, in '
        'order: what it imports, what imports it (its own feature first), the '
        'tests that reach it, the imports and importers two steps out, then '
        'the files git history shows changing with it, which imports do not '
        'show: .arb files, goldens, pubspec.yaml. Each has its "size" in '
        'bytes, the "reason" and, for the last ones, in how many of the '
        '"commits" that touch the file it changed "together". Given "budget", '
        'a file that does not fit in what is left has "cut" true: read the '
        'others. A "binary" file is not counted. "history" says when git has '
        'none. Generated files are left out. Writes nothing.',
    properties: {
      'path': {
        'type': 'string',
        'description': 'The Dart file to edit, from the project root, or its '
            'package: URI.',
      },
      'budget': {
        'type': 'integer',
        'minimum': 1,
        'description': 'How many bytes of files to read at most. None cuts '
            'nothing.',
      },
      'feature_depth': _featureDepthSchema,
    },
    required: ['path'],
    writes: false,
    args: (a) => [
          '--context=${_string(a, 'path', required: true)}',
          ...switch (a['budget']) {
            null => const [],
            final int budget => ['--budget=$budget'],
            _ => throw const FormatException(
                '"budget" must be a whole number of bytes.'),
          },
          ..._featureDepth(a),
        ],
  ),
  'where': (
    description: 'Find the project file a package: URI names, with its '
        'package, or the package: URI of a path. Given "from", the import '
        'line "from" needs to reach that file, whether the query is a path or '
        'a package: URI, relative or package: as the project writes them. '
        'Writes nothing.',
    properties: {
      'query': {
        'type': 'string',
        'description': 'A package: URI, or a path from the project root.',
      },
      'from': {
        'type': 'string',
        'description': 'The Dart file the import goes in, from the project '
            'root.',
      },
    },
    required: ['query'],
    writes: false,
    args: (a) => [
          '--where=${_string(a, 'query', required: true)}',
          if (_string(a, 'from') case final from?) '--from=$from',
        ],
  ),
  'find_name': (
    description: 'Find where a public top-level name is declared: a class, '
        'mixin, enum, extension, extension type, typedef, function, getter '
        'or variable. It looks in the project files, then in the dart: '
        'libraries of the SDK, then in the packages the project depends on '
        '(read from .dart_tool/package_config.json, so run dart pub get '
        'first). Each match has its kind, file, line and the URI to import: '
        'for a project file the package: URI and the project files that '
        'export it, for a dependency or dart: library its public one, never '
        'a file under src/, with "source" saying where it comes from '
        '(project, sdk, dependency, or transitive for a package that is not '
        'in the pubspec). Given "from", the import line "from" needs to use '
        'it, relative or package: as the project writes them. Use it '
        'instead of grep before you import a name. A part\'s names are its '
        'library\'s. A name under the lib/src/ of another package of the '
        'project is imported from a public library of that package, and the '
        'line is null when none exports it. A name declared nowhere is an '
        'error. Writes nothing.',
    properties: {
      'names': {
        'type': 'array',
        'items': {'type': 'string'},
        'minItems': 1,
        'description': 'The names to look up, such as UserRepository.',
      },
      'from': {
        'type': 'string',
        'description': 'The Dart file the import goes in, from the project '
            'root.',
      },
    },
    required: ['names'],
    writes: false,
    args: (a) => [
          '--find',
          if (_string(a, 'from') case final from?) '--from=$from',
          '--',
          ..._strings(a, 'names'),
        ],
  ),
  'uses': (
    description: 'The project files that mention a public top-level name (a '
        'class, mixin, enum, extension, typedef, function or variable) and '
        'import it from the file that declares it, directly or through a '
        'barrel, each with the lines that do, and the tests that reach them. '
        'Use it before you rename or change a class or a function, instead '
        'of grep, which matches comments, strings, longer names and another '
        'file\'s class of the same name. It reads text, not types: a use '
        'through an extension member, a typedef alias or a dynamic call is '
        'missed, and anything else of the same name in those files, such as '
        'a local variable or a method, is listed too. When several project files declare the name it is an error, '
        'with "ambiguous": true and the "candidates": call again with '
        '"<path>:<Name>". An empty "files" means no other file mentions it, '
        'not that it is unused: for an extension, "warnings" says so. Writes '
        'nothing.',
    properties: {
      'name': {
        'type': 'string',
        'description': 'The name, such as UserRepository, or the file that '
            'declares it too: lib/features/cart/failure.dart:Failure. A '
            'package: URI works in place of the path.',
      },
    },
    required: ['name'],
    writes: false,
    args: (a) => ['--uses=${_string(a, 'name', required: true)}'],
  ),
  'add_missing_imports': (
    description: 'Add the imports the analyzer reports as missing in the '
        'given Dart files, or in the whole project when none is given, then '
        'sort them. A name gets the import of the one project file that '
        'declares it at its top level, or of the public library that exports '
        'it when that file is under the lib/src/ of another package. A name '
        'declared nowhere, in several files, or in such a file that no public '
        'library exports, is listed under "notAdded" with the reason and the '
        'candidates, and nothing is written for it. Runs dart analyze, so the '
        'project must resolve (dart pub get). Returns the JSON document of '
        '--add-missing: "added", "notAdded" and the files changed. "files" '
        'holds regular expressions on the path, as in sort_imports.',
    properties: {
      'files': _pathsSchema('Dart files or regular expressions, from the '
          'project root. None looks at the whole project.'),
    },
    required: [],
    writes: true,
    args: (a) => ['--add-missing', '--', ..._strings(a, 'files')],
  ),
  'place_file': (
    description: 'Suggest the folder for a new Dart file from where the '
        'project keeps the files that share its suffix, the last _word of '
        'the name (_repository, _page, _bloc): the folder, with each '
        'feature\'s own written *, as in lib/features/*/data/, and how many '
        'of those files it holds. Given "feature", the full path in that '
        'feature. Ask it before you create a file. No folder that holds 3 of '
        'them or more and two in every three is an error: the layout does '
        'not say, so do not guess. Writes nothing.',
    properties: {
      'name': {
        'type': 'string',
        'description': 'The new file\'s name, such as cart_repository.dart.',
      },
      'feature': {
        'type': 'string',
        'description': 'The feature folder the file is for, from the project '
            'root, such as lib/features/cart.',
      },
      'feature_depth': _featureDepthSchema,
    },
    required: ['name'],
    writes: false,
    args: (a) => [
          '--place=${_string(a, 'name', required: true)}',
          if (_string(a, 'feature') case final feature?) '--feature=$feature',
          ..._featureDepth(a),
        ],
  ),
  'project_map': (
    description: 'A short Markdown map of the project: its packages, entry '
        'points, features with what each imports, its main public names and '
        'its note from the config, the most imported files, '
        'the forbidden_imports rules and the count of import cycles, dead '
        'files, forbidden imports and files no test reaches. Read it before '
        'working on an unfamiliar project. Writes nothing. Returns the JSON '
        'document of --map, the '
        'Markdown under "map" and each feature\'s names and note under '
        '"features".',
    properties: {'feature_depth': _featureDepthSchema},
    required: [],
    writes: false,
    args: (a) => ['--map', ..._featureDepth(a)],
  ),
  'affected_tests': (
    description: 'The tests that reach the changed files through the import '
        'graph, each with the reason, the shortest chain of imports first: '
        'the tests to run after a change. Give the changed paths, or "since" '
        'to read them from git. Writes nothing. '
        '"paths" holds plain paths or package: URIs, not regular '
        'expressions. Run the tests under integration_test/ apart, with '
        'flutter test integration_test: flutter test refuses to run them '
        'with unit tests.',
    properties: {
      'paths': _pathsSchema('The changed files, from the project root, or '
          'their package: URIs.'),
      'since': {
        'type': 'string',
        'description': 'A git ref: the files changed since the commit it and '
            'HEAD share, uncommitted and untracked ones included. Instead of '
            '"paths".',
      },
    },
    required: [],
    writes: false,
    args: (a) => [
          '--affected',
          if (_string(a, 'since') case final since?) '--since=$since',
          '--',
          ..._strings(a, 'paths'),
        ],
  ),
  'extract_declaration': (
    description: 'Move one top-level declaration, such as a class or a '
        'function, with its doc comment and annotations, to a new Dart file, '
        'give that file the imports it needs, and fix the file it was in, the '
        'files that use it and the barrels that export it. Use it to split a '
        'file instead of cutting and pasting. When several project files '
        'declare the name it is an error, with "ambiguous": true and the '
        '"candidates": call again with "<path>:<Name>". It refuses, and '
        'writes nothing, when the declaration uses a private name of its '
        'file, the file has parts, or "to" exists. dry_run (the default) '
        'writes nothing and returns the diff; call it again with dry_run '
        'false to write.',
    properties: {
      'name': {
        'type': 'string',
        'description': 'The name, such as CartItem, or the file that declares '
            'it too: lib/features/cart/cart_page.dart:CartItem. A package: '
            'URI works in place of the path.',
      },
      'to': {
        'type': 'string',
        'description': 'The new .dart file, from the project root.',
      },
      'dry_run': _dryRunSchema,
    },
    required: ['name', 'to'],
    writes: true,
    args: (a) => [
          '--extract',
          ..._dryRun(a),
          '--',
          _string(a, 'name', required: true)!,
          _string(a, 'to', required: true)!,
        ],
  ),
  'move_files': (
    description: 'Move a Dart file or a folder and rewrite every import, '
        'export and part that points at a moved file, then sort the files it '
        'touched. Use it instead of mv or git mv, which leave those imports '
        'broken. Give "from" and "to" for one move, or "moves" for several in '
        'one all-or-nothing run. It refuses a move that adds an import cycle '
        'or breaks a forbidden_imports rule. dry_run (the default) writes '
        'nothing and returns the diff; call it again with dry_run false to '
        'move.',
    properties: {
      'from': {
        'type': 'string',
        'description': 'The Dart file or the folder to move, from the project '
            'root.',
      },
      'to': {
        'type': 'string',
        'description': 'Where it goes, from the project root: a .dart path '
            'for a file, a folder path for a folder.',
      },
      'moves': {
        'type': 'array',
        'items': {
          'type': 'array',
          'items': {'type': 'string'},
          'minItems': 2,
          'maxItems': 2,
        },
        'description': 'Several moves, each [from, to] as "from" and "to" '
            'take them. Instead of "from" and "to".',
      },
      'dry_run': _dryRunSchema,
    },
    required: [],
    writes: true,
    args: (a) {
      final dryRun = _dryRun(a);
      if (!a.containsKey('moves')) {
        return [
          '--move',
          ...dryRun,
          '--',
          _string(a, 'from', required: true)!,
          _string(a, 'to', required: true)!,
        ];
      }
      if (a.containsKey('from') || a.containsKey('to')) {
        throw const FormatException(
            'Give "moves", or "from" and "to", not both.');
      }
      return ['--moves=${_movesFile(a['moves'])}', ...dryRun];
    },
  ),
};

/// The `root` every tool takes (#434): `tools/list` adds it to each schema,
/// and [_callTool] reads it.
const _rootSchema = <String, Object>{
  'type': 'string',
  'description': 'The project folder to work on, the one with its '
      'pubspec.yaml, absolute or from the folder the server started in, which '
      'is the default. It may be inside that folder (a package of a monorepo '
      'with no pubspec.yaml at its root) or in a git worktree of its '
      'repository. Every other path is from it.',
};

/// The `dry_run` of the tools that write more than a sort.
const _dryRunSchema = <String, Object>{
  'type': 'boolean',
  'description': 'Write nothing and return the diff. Default true.',
};

/// The flags for the `dry_run` in a tool's [arguments], on when it is missing.
/// A string "false" ran a dry run without a word.
List<String> _dryRun(Map<Object?, Object?> arguments) =>
    switch (arguments['dry_run']) {
      false => const [],
      null || true => const ['--dry-run', '--diff'],
      _ => throw const FormatException('"dry_run" must be true or false.'),
    };

/// The folder [_movesFile] wrote in, deleted when the tool call ends.
Directory? _scratch;

/// move_files' [moves] as the file `--moves` reads, one `<from> <to>` line
/// each, in a new temporary folder that [_callTool] deletes.
String _movesFile(Object? moves) {
  if (moves is! List ||
      moves.isEmpty ||
      moves.any(
          (m) => m is! List || m.length != 2 || m.any((p) => p is! String))) {
    throw const FormatException(
        '"moves" must be a list of one [from, to] pair of strings or more.');
  }
  final lines = StringBuffer();
  for (final move in moves.cast<List<Object?>>()) {
    for (final path in move.cast<String>()) {
      // A --moves line is split at blanks, and # starts a comment there.
      if (_noNul('moves', path).isEmpty ||
          path.contains(RegExp(r'\s')) ||
          path.startsWith('#')) {
        throw FormatException('"moves" holds "$path", which a --moves line '
            'cannot: it is empty, has a blank or starts with #.');
      }
    }
    lines.writeln(move.join(' '));
  }
  final scratch =
      _scratch = Directory.systemTemp.createTempSync('tidy_imports_mcp');
  return (File('${scratch.path}/moves.txt')..writeAsStringSync('$lines')).path;
}

/// A JSON Schema for a list of paths, described by [description].
Map<String, Object> _pathsSchema(String description) => {
      'type': 'array',
      'items': {'type': 'string'},
      'description': description,
    };

/// The `feature_depth` of the tools whose mode takes `--feature-depth`: a
/// `lib/features/<name>/` project had no way to ask at depth 2 (#391).
const _featureDepthSchema = <String, Object>{
  'type': 'integer',
  'minimum': 1,
  'description': 'How many folders under lib/ make a feature, as '
      'feature_depth in the config, which it overrides. '
      'lib/features/<name>/ wants 2.',
};

/// `--feature-depth` from the `feature_depth` in a tool's [arguments], none
/// when it is missing.
List<String> _featureDepth(Map<Object?, Object?> arguments) =>
    switch (arguments['feature_depth']) {
      null => const [],
      final int depth => ['--feature-depth=$depth'],
      _ =>
        throw const FormatException('"feature_depth" must be a whole number.'),
    };

/// The list of strings under [key] in a tool's [arguments], empty when it is
/// missing. Anything else is a FormatException, which the server answers as
/// invalid params.
List<String> _strings(Map<Object?, Object?> arguments, String key) =>
    switch (arguments[key]) {
      null => const [],
      final List<Object?> list when list.every((e) => e is String) => [
          for (final value in list.cast<String>()) _noNul(key, value),
        ],
      _ => throw FormatException('"$key" must be a list of strings.'),
    };

/// The string under [key] in a tool's [arguments], or null when it is
/// missing and not [required].
String? _string(Map<Object?, Object?> arguments, String key,
        {bool required = false}) =>
    switch (arguments[key]) {
      final String value => _noNul(key, value),
      null when !required => null,
      _ => throw FormatException('"$key" must be a string.'),
    };

/// [value], an argument for the program a tool runs. The system cuts an
/// argument at a NUL, so one that holds a NUL is refused: the pattern
/// "a\u0000b" ran as "a" and matched every file.
String _noNul(String key, String value) => value.contains('\u0000')
    ? throw FormatException('"$key" holds a NUL character, which no program '
        'argument can hold.')
    : value;

/// `--mcp`: an MCP server on stdin and stdout, JSON-RPC 2.0 with one message
/// per line (#142). It answers `initialize`, `ping`, `tools/list`,
/// `tools/call`, `resources/list`, `resources/templates/list` (none) and
/// `resources/read`, ignores notifications, and answers any other method with
/// an error. Only protocol messages go to stdout; the modes' stderr goes to
/// stderr. Returns when stdin closes.
Future<void> _mcp() async {
  // Bytes, so the protocol is UTF-8 whatever the console's code page is.
  void send(Object? id, String key, Object value) => io.stdout.add(
      utf8.encode('${jsonEncode({'jsonrpc': '2.0', 'id': id, key: value})}\n'));

  // A byte that is not UTF-8 is a parse error, not the end of the server.
  final lines = stdin
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());
  await for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final Object? message;
    try {
      message = jsonDecode(line);
    } on FormatException {
      send(null, 'error', {'code': -32700, 'message': 'Parse error.'});
      continue;
    }
    // An id is a string or an integer; MCP forbids null. Any other is not
    // echoed: one nested deep enough overflowed the stack writing it back,
    // 1e400 is Infinity, which cannot be written, and an integer past 64
    // bits is a double that comes back as another number (#332).
    final id = message is Map ? message['id'] : null;
    final validId = id is String || id is int;
    // A response (a result or an error) to nothing we asked gets no answer.
    if (message is Map &&
        message['method'] == null &&
        (message.containsKey('result') || message.containsKey('error'))) {
      continue;
    }
    if (message is! Map ||
        message['jsonrpc'] != '2.0' ||
        message['method'] is! String ||
        message.containsKey('id') && !validId) {
      send(validId ? id : null, 'error',
          {'code': -32600, 'message': 'Invalid request.'});
      continue;
    }
    // A notification, notifications/initialized among them, gets no answer.
    if (!message.containsKey('id')) continue;
    final params = message['params'] is Map ? message['params'] as Map : {};

    final Object? result;
    try {
      result = switch (message['method']) {
        'initialize' => {
            // The tools are the same in every version before the stateless
            // one, so the client's is kept when it is one of them. 2025-03-26
            // is not: it requires batches, which this server does not read.
            'protocolVersion': const [
              '2024-11-05',
              '2025-06-18',
              '2025-11-25',
            ].contains(params['protocolVersion'])
                ? params['protocolVersion']
                : '2025-11-25',
            'capabilities': {
              'tools': <String, Object>{},
              'resources': <String, Object>{},
            },
            'serverInfo': {
              'name': version.packageName,
              'version': version.packageVersion,
            },
            'instructions': mcpInstructions,
          },
        'ping' => <String, Object>{},
        'tools/list' => {
            'tools': [
              for (final MapEntry(key: name, value: tool) in _tools.entries)
                {
                  'name': name,
                  'description': tool.description,
                  'inputSchema': {
                    'type': 'object',
                    'properties': {...tool.properties, 'root': _rootSchema},
                    'required': tool.required,
                    'additionalProperties': false,
                  },
                  'annotations': {
                    'readOnlyHint': !tool.writes,
                    if (tool.writes) 'destructiveHint': true,
                  },
                },
            ],
          },
        // The file move_files wrote for --moves goes however the call ends.
        'tools/call' => await _callTool(params).whenComplete(() {
            try {
              _scratch?.deleteSync(recursive: true);
            } on FileSystemException {
              // Already gone.
            }
            _scratch = null;
          }),
        'resources/list' => {
            'resources': [_mapResource],
          },
        // Part of the capability: a client may list both.
        'resources/templates/list' => {'resourceTemplates': <Object>[]},
        'resources/read' => await _readResource(params),
        _ => null,
      };
    } on FormatException catch (e) {
      send(id, 'error', {'code': -32602, 'message': e.message});
      continue;
    } on _ResourceError catch (e) {
      send(id, 'error', {'code': e.code, 'message': e.message});
      continue;
    }
    if (result == null) {
      send(id, 'error', {
        'code': -32601,
        'message': 'Method not found: ${message['method']}.',
      });
    } else {
      send(id, 'result', result);
    }
  }
}

/// The one resource of `--mcp` (#308): the Markdown of `--map`, for a client
/// to attach without the model calling `project_map`.
/// A URI scheme cannot hold the package name's `_`.
const _mapResource = {
  'uri': 'tidy-imports://map',
  'name': 'map',
  'title': 'Project map',
  'description': 'A short Markdown map of the project: its packages, entry '
      'points, features, most imported files, import rules and health.',
  'mimeType': 'text/markdown',
};

/// Why `resources/read` has no contents to give, with its JSON-RPC [code].
class _ResourceError implements Exception {
  _ResourceError(this.code, this.message);

  final int code;
  final String message;
}

/// The contents of the resource [params] names, from a fresh `project_map`
/// call. A resource has no `isError`, so a map that failed is an error.
Future<Map<String, Object>> _readResource(Map<Object?, Object?> params) async {
  final uri = params['uri'];
  // Only a string is written back, as in [_callTool].
  if (uri is! String) {
    throw const FormatException('"uri" must be the URI of a resource.');
  }
  if (uri != _mapResource['uri']) {
    // The code MCP gives a resource that is not found.
    throw _ResourceError(-32002, 'Unknown resource: $uri.');
  }
  final result = await _callTool({'name': 'project_map'});
  final text = (result['content'] as List<Map<String, String>>).first['text']!;
  Object? document;
  try {
    document = jsonDecode(text);
  } on FormatException {
    // Not a document: [text] says why the program did not run.
  }
  if (document case {'map': final String map} when result['isError'] == false) {
    return {
      'contents': [
        {'uri': uri, 'mimeType': _mapResource['mimeType'], 'text': map},
      ],
    };
  }
  throw _ResourceError(
      -32603,
      switch (document) {
        {'errors': final List<Object?> errors} when errors.isNotEmpty =>
          errors.join('\n'),
        _ => text,
      });
}

/// The document `--format=json --find [names]` prints in [currentPath], with
/// `--from=[from]` when given, made in this process (#313): the same
/// preparation as [main]'s ([_readPubspec], [_readConfig], [_fromConfig]) and
/// the same [_find]. What would end a run is in the document's `errors`, and
/// the run's own state, the document it was writing, is put back as it was.
Future<Map<String, Object?>> _findInProcess(
  String currentPath,
  List<String> names,
  String? from,
) async {
  final saved = _json;
  final document = _json = _newDocument('find');
  try {
    if (names.isEmpty) throw _Refusal(_findNeedsNames);
    final (yaml: pubspec, :name) = _readPubspec(currentPath);
    final config = _readConfig(currentPath, pubspec);
    // What main checks before a mode that reads the project's graph.
    final List<String> members;
    try {
      members = _workspaceMembers(currentPath, pubspec['workspace']);
      files.compilePatterns(config.includeFiles, 'include_files entry');
      files.filePatterns(currentPath, const []);
      files.compilePatterns(config.ignoredFiles, 'ignored_files entry');
    } on FormatException catch (e) {
      throw _Refusal(e.message);
    } on FileSystemException catch (e) {
      throw _Refusal(_unlistable(currentPath, e));
    }
    final form = _fromConfig(currentPath, name, config, from);
    document['ok'] = _find(
          currentPath,
          name,
          names,
          from,
          includeFiles: config.includeFiles,
          members: members,
          package: _importForm(form.relativeImports, form.packageImports),
        ) ==
        0;
  } on _Refusal catch (refusal) {
    _sayRefusal(refusal);
    document['ok'] = false;
  } finally {
    _json = saved;
  }
  return document;
}

/// The folder a tool call works on (#434): the one the server started in, or
/// the real path of [root], links and `..` resolved. The tools that write go
/// where it says, so it names only that folder, a worktree of its repository,
/// or a folder inside one of them; any other is a [FormatException].
String _callRoot(String? root) {
  final start = Directory.current.path;
  if (root == null) return start;
  if (!Directory(root).existsSync()) {
    throw FormatException('"root" is "$root", which is not a folder.');
  }
  final path = Directory(root).resolveSymbolicLinksSync();
  bool isIn(String folder) {
    try {
      final real = Directory(folder).resolveSymbolicLinksSync();
      final separator = Platform.pathSeparator;
      return path == real ||
          path.startsWith(real.endsWith(separator) ? real : '$real$separator');
    } on FileSystemException {
      return false;
    }
  }

  // The real path of the repository [folder] is of, null when it is of none.
  String? repositoryOf(String folder) {
    final out = _runGit(folder, ['rev-parse', '--git-common-dir']).out?.trim();
    if (out == null) return null;
    // `.git` in the main checkout, absolute in a worktree.
    return Directory(Directory(out).isAbsolute ? out : '$folder/$out')
        .resolveSymbolicLinksSync();
  }

  if (isIn(start)) return path;
  // One block a worktree, `worktree <path>` its first line. A bare repository
  // is no worktree.
  final (:out, :said, :ran) =
      _runGit(start, ['worktree', 'list', '--porcelain']);
  final worktrees = [
    for (final block in (out ?? '').split('\n\n'))
      if (block.startsWith('worktree ') && !block.split('\n').contains('bare'))
        block.split('\n').first.substring('worktree '.length),
  ];
  // Git goes on listing a worktree whose folder was deleted and used for
  // something else, so the folder has to be of this repository too.
  final repository = repositoryOf(start);
  bool isOurs(String worktree) => repositoryOf(worktree) == repository;
  if (worktrees.any((w) => isIn(w) && isOurs(w))) return path;
  final allowed = {start, ...worktrees.where(isOurs)}.join(', ');
  throw FormatException('"root" is $path, which is outside the folders it may '
      'name: $allowed, or a folder inside one of them. Nothing was read or '
      'written there.'
      '${out != null ? '' : ' The worktrees of its repository could not be '
          'listed: ${ran ? '`git worktree list` failed' : 'git could not run'}'
          ': $said'}');
}

/// Runs the tool [params] names with its arguments: this program again, in
/// the folder [_callRoot] gives, with `--format=json`, except `find_name`,
/// which [_findInProcess] runs. The result is the document it printed, then
/// the folder it is about, and `isError` says its `errors` are not empty.
Future<Map<String, Object>> _callTool(Map<Object?, Object?> params) async {
  final name = params['name'];
  final tool = _tools[name];
  // Only a string is written back: a list nested deep enough overflowed the
  // stack turning it into text.
  if (tool == null) {
    throw FormatException(name is String
        ? 'Unknown tool: $name.'
        : '"name" must be the name of a tool.');
  }
  final arguments = params['arguments'] ?? {};
  if (arguments is! Map) {
    throw const FormatException('"arguments" must be an object.');
  }
  // None until "root" is read, and when it is refused.
  String? folder;
  Map<String, Object> answer(String text, {required bool isError}) => {
        'content': [
          {'type': 'text', 'text': text},
          if (folder != null)
            {
              'type': 'text',
              'text': [
                'Folder: $folder',
                if (!File('$folder/pubspec.yaml').existsSync())
                  'It has no pubspec.yaml. Pass "root", the folder with the '
                      'pubspec.yaml of the project to work on.',
              ].join('\n'),
            },
        ],
        'isError': isError,
      };
  final String root;
  try {
    folder = root = _callRoot(_string(arguments, 'root'));
  } on FormatException catch (e) {
    return answer(e.message, isError: true);
  } on FileSystemException catch (e) {
    // Such as a worktree removed under a server that started in it.
    return answer('could not open the folder to work on: ${e.message}',
        isError: true);
  }
  // A bad argument is the model's to fix, so it gets the sentence (MCP
  // 2025-11-25, tool execution errors). One it misspelled was dropped in
  // silence, and the tool ran without it.
  for (final key in arguments.keys) {
    if (key != 'root' && !tool.properties.containsKey(key)) {
      final takes =
          [...tool.properties.keys, 'root'].map((k) => '"$k"').join(', ');
      return answer('$name takes no argument "$key"; it takes $takes.',
          isError: true);
    }
  }
  final List<String> args;
  try {
    args = tool.args(arguments);
  } on FormatException catch (e) {
    return answer(e.message, isError: true);
  } on FileSystemException catch (e) {
    return answer('could not write the moves for --moves: ${e.message}',
        isError: true);
  }

  // find_name runs in this process, so what it read of the packages and the
  // SDK is still read when the next call comes (#313). The document is the
  // one the program prints under --format=json, as it is the same run.
  if (name == 'find_name') {
    try {
      final document = await _findInProcess(
          root, _strings(arguments, 'names'), _string(arguments, 'from'));
      final errors = document['errors'];
      return answer(const JsonEncoder.withIndent('  ').convert(document).trim(),
          isError: errors is List && errors.isNotEmpty);
    } on Object catch (e, stack) {
      // Whatever it is, it is this call's: the server goes on.
      stderr.writeln('$e\n$stack');
      return answer('could not run find_name: $e', isError: true);
    }
  }

  // On the VM the script runs again under it; a compiled binary is the
  // program itself.
  final onVm = _dartExecutable() != 'dart';
  final ProcessResult result;
  try {
    result = await Process.run(
      Platform.resolvedExecutable,
      [
        if (onVm) ...[
          ...Platform.executableArguments,
          Platform.script.toFilePath()
        ],
        '--format=json',
        ...args,
      ],
      workingDirectory: root,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  } on ProcessException catch (e) {
    // The program was replaced or removed under a long-running server, or
    // the arguments are past what the system passes to a process.
    return answer('could not run tidy_imports: ${e.message}', isError: true);
  }
  stderr.write(result.stderr);
  final out = '${result.stdout}'.trim();
  // isError says the tool failed. A check that finds unsorted files did its
  // job: its document says ok: false, with no error.
  Object? document;
  try {
    document = jsonDecode(out);
  } on FormatException {
    document = null;
  }
  final errors = document is Map ? document['errors'] : null;
  return answer(out.isEmpty ? '${result.stderr}'.trim() : out,
      isError: errors is List ? errors.isNotEmpty : result.exitCode != 0);
}
