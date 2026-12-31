// Project imports:
import 'package:tidy_imports/src/config.dart';
import 'package:tidy_imports/src/graph.dart';

/// Built-in group labels, in emission order, paired with their emoji.
const _groupLabels = <List<String>>[
  ['Dart', '🎯'],
  ['Flutter', '🐦'],
  ['Package', '📦'],
  ['Project', '🌎'],
  ['Test', '🧪'],
];

/// How many lines an annotation may span before [_annotationSpan] gives up
/// and treats its `@` line as ordinary source.
///
/// The bound exists only so malformed input cannot swallow a file. A directive
/// has none: since Dart 3.7 the tall style puts every `show`/`hide` name on its
/// own line, and a bound of 512 lines read a long `show` list as one that never
/// ends. [_scanDirective] stops at the first line no directive holds (#346).
const _annotationLimit = 512;

/// How [sortImports] shapes a file.
///
/// The defaults are the CLI's defaults: `sortImports(lines, name)` writes
/// what `dart run tidy_imports` writes for a project with no configuration.
class SortOptions {
  /// Whether each group header carries its emoji (`// 🎯 Dart imports:`).
  final bool emojis;

  /// Whether the group headers are left out.
  final bool noComments;

  /// Whether the blank lines between groups are left out.
  final bool noBlankLines;

  /// Extra groups between the package and project groups, each holding the
  /// imports whose directive contains its pattern. The first tier that
  /// matches wins.
  final List<CustomTier> customTiers;

  /// Whether the project group is split by folder.
  final bool groupProjectByFolder;

  /// How many folder segments the project group is split by. 0 keeps the
  /// whole path; above 0 it turns [groupProjectByFolder] on by itself.
  final int groupProjectByFolderDepth;

  /// Whether test doubles (files named with one of [testImportPrefixes]) get
  /// their own group.
  final bool testImports;

  /// The file-name prefixes [testImports] treats as test doubles.
  final List<String> testImportPrefixes;

  /// Whether a blank line separates the `package:<self>/…` and relative
  /// halves of the project group. On by default, as `dart format` 3.13+
  /// writes it; suppressed under [noBlankLines].
  final bool separateRelativeImports;

  /// Whether `export` directives are sorted into their own block.
  final bool sortExports;

  /// Drops a directive that repeats one already kept, keeping the first
  /// occurrence.
  ///
  /// It compares text, not meaning, so it only ever folds away a directive
  /// written identically twice — the shape a merge or a double auto-import
  /// produces. An `// ignore:` right above a directive counts as part of it;
  /// an annotation or a note above the dropped copy moves onto the kept one,
  /// so nothing written there is lost. Removing an import that is merely
  /// *unused* is a different question, one that needs a resolved element
  /// model; `dart fix --apply --code=unused_import` answers it, and the CLI's
  /// `--remove-unused` runs exactly that before sorting.
  final bool removeDuplicates;

  /// Drops the groups entirely and emits one alphabetical run per section —
  /// `dart:`, then `package:`, then relative — which is the order the
  /// `directives_ordering` lint expects. Grouping options are ignored under
  /// it, since there are no groups left to shape (import_sorter#58, #28).
  final bool flat;

  /// Rewrites `package:<packageName>/…` URIs as paths relative to the
  /// `libRelativePath` given to [sortImports], the file's own location under
  /// `lib/`. Without that path there is nothing to be relative *to*, so the
  /// rewrite is skipped — as it is for files outside `lib/`, which cannot
  /// reach it with a relative URI at all (import_sorter#59).
  final bool relativeImports;

  /// The other direction, for `always_use_package_imports`: a relative URI
  /// becomes `package:<packageName>/…`, its `..` stopping at `lib/` as Dart's
  /// does (#371). One that is root-relative (`/x.dart`) or carries a scheme is
  /// left as written. The two are opposites, so [sortImports] throws an
  /// [ArgumentError] when both are on.
  final bool packageImports;

  /// Whether [relativeImports] and [packageImports] rewrite `export`
  /// directives too, which [sortExports] brings to them. No lint reads an
  /// export's URI, so off, each one is sorted by its URI as written (#424).
  final bool rewriteExports;

  /// Keeps a `//` or `/* */` comment written directly above a directive with
  /// that directive. Off by default: without it such a comment is not part of
  /// the directive, so once the block has been rebuilt it ends up below the
  /// sorted imports, explaining whatever now follows it. A comment above the
  /// *first* directive is the file's own header either way and stays on top.
  final bool attachComments;

  const SortOptions({
    this.emojis = false,
    this.noComments = false,
    this.noBlankLines = false,
    this.customTiers = const [],
    this.groupProjectByFolder = false,
    this.groupProjectByFolderDepth = 0,
    this.testImports = false,
    this.testImportPrefixes = TidyConfig.defaultTestImportPrefixes,
    this.separateRelativeImports = true,
    this.sortExports = false,
    this.removeDuplicates = false,
    this.flat = false,
    this.relativeImports = false,
    this.packageImports = false,
    this.rewriteExports = true,
    this.attachComments = false,
  });

  /// The options [config] asks for. The CLI starts from these and lets each
  /// flag typed on the command line override its option.
  SortOptions.fromConfig(TidyConfig config)
      : this(
          emojis: config.emojis,
          noComments: config.noComments,
          noBlankLines: config.noBlankLines,
          customTiers: config.customTiers,
          groupProjectByFolder: config.groupProjectByFolder,
          groupProjectByFolderDepth: config.groupProjectByFolderDepth,
          testImports: config.testImports,
          testImportPrefixes: config.testImportPrefixes,
          separateRelativeImports: config.separateRelativeImports,
          sortExports: config.sortExports,
          removeDuplicates: config.removeDuplicates,
          flat: config.flat,
          relativeImports: config.relativeImports,
          packageImports: config.packageImports,
          rewriteExports: config.rewriteExports,
          attachComments: config.attachComments,
        );

  /// A copy with the given options replaced.
  SortOptions copyWith({
    bool? emojis,
    bool? noComments,
    bool? noBlankLines,
    List<CustomTier>? customTiers,
    bool? groupProjectByFolder,
    int? groupProjectByFolderDepth,
    bool? testImports,
    List<String>? testImportPrefixes,
    bool? separateRelativeImports,
    bool? sortExports,
    bool? removeDuplicates,
    bool? flat,
    bool? relativeImports,
    bool? packageImports,
    bool? rewriteExports,
    bool? attachComments,
  }) =>
      SortOptions(
        emojis: emojis ?? this.emojis,
        noComments: noComments ?? this.noComments,
        noBlankLines: noBlankLines ?? this.noBlankLines,
        customTiers: customTiers ?? this.customTiers,
        groupProjectByFolder: groupProjectByFolder ?? this.groupProjectByFolder,
        groupProjectByFolderDepth:
            groupProjectByFolderDepth ?? this.groupProjectByFolderDepth,
        testImports: testImports ?? this.testImports,
        testImportPrefixes: testImportPrefixes ?? this.testImportPrefixes,
        separateRelativeImports:
            separateRelativeImports ?? this.separateRelativeImports,
        sortExports: sortExports ?? this.sortExports,
        removeDuplicates: removeDuplicates ?? this.removeDuplicates,
        flat: flat ?? this.flat,
        relativeImports: relativeImports ?? this.relativeImports,
        packageImports: packageImports ?? this.packageImports,
        rewriteExports: rewriteExports ?? this.rewriteExports,
        attachComments: attachComments ?? this.attachComments,
      );
}

/// Sort the imports of a dart file.
///
/// Returns [ImportSortData] containing the sorted file content and whether
/// any changes were made. Pure: it reads nothing, writes nothing, and never
/// terminates the process — what an unsorted file means is the caller's call.
///
/// [options] shapes the result; its defaults are the CLI's.
/// [libRelativePath] is the file's path under `lib/`, which
/// [SortOptions.relativeImports] and [SortOptions.packageImports] resolve
/// against; leave it out for a file outside `lib/`.
///
/// Throws an [ArgumentError] when [options] asks for both
/// [SortOptions.relativeImports] and [SortOptions.packageImports].
ImportSortData sortImports(
  List<String> lines,
  String packageName, {
  SortOptions options = const SortOptions(),
  String? libRelativePath,
}) {
  final SortOptions(
    :emojis,
    :noComments,
    :noBlankLines,
    :customTiers,
    :groupProjectByFolder,
    :groupProjectByFolderDepth,
    :testImports,
    :testImportPrefixes,
    :separateRelativeImports,
    :sortExports,
    :removeDuplicates,
    :flat,
    :relativeImports,
    :packageImports,
    :rewriteExports,
    :attachComments,
  ) = options;

  if (relativeImports && packageImports) {
    throw ArgumentError(
      'relativeImports and packageImports rewrite in opposite directions; '
      'pass at most one of them.',
    );
  }

  // The loop reads a copy, in which a line may be split in two (#197).
  final input = lines;
  lines = [...input];

  // Asking for a folder depth is asking for folder grouping; requiring both
  // options only creates a way to set the depth and see nothing happen.
  final groupByFolder = groupProjectByFolder || groupProjectByFolderDepth > 0;

  String groupComment(String name, String emoji, String noun) =>
      '//${emojis ? ' $emoji ' : ' '}$name $noun:';

  // `dart format` trims trailing whitespace, and a header it has trimmed has
  // to read back as ours or every run stacks another one (#108).
  String tierComment(CustomTier tier) =>
      '//${emojis ? ' 🧩 ' : ' '}${tier.name}'.trimRight();

  // Every header we have ever emitted, so a re-run strips it instead of
  // stacking a second one on top.
  final strippable = <String>{'// 📱 Flutter imports:'};
  for (final noun in const ['imports', 'exports']) {
    for (final label in _groupLabels) {
      strippable
        ..add('// ${label[0]} $noun:')
        ..add('// ${label[1]} ${label[0]} $noun:');
    }
  }
  for (final tier in customTiers) {
    strippable
      ..add('// ${tier.name}'.trimRight())
      ..add('// 🧩 ${tier.name}'.trimRight());
  }

  final beforeLines = <String>[];
  final afterLines = <String>[];

  final imports = _Buckets(customTiers);
  final exports = _Buckets(customTiers);

  // Under [flat] there are no groups, so the buckets stay empty and everything
  // lands in one run per directive kind.
  final flatImports = <_Directive>[];
  final flatExports = <_Directive>[];

  bool startsDirective(String line) {
    final code = _leadingCode(line);
    return _opensImport.hasMatch(code) ||
        (sortExports && _opensExport.hasMatch(code));
  }

  // The first line from [index] on that is not blank, a comment or an
  // annotation, and its code: what a header above them stands over. The code
  // of a line a `/* */` closes on is what follows the `*/` (#197).
  (int, String) pastNotes(int index) {
    final mask = _CommentMask();
    var i = index;
    while (i < lines.length) {
      final line = lines[i];
      final code = mask.mask(line);
      final step = code.trim().isEmpty
          ? 1
          : line.trimLeft().startsWith('@')
              ? _annotationSpan(lines, i)
              : 0;
      if (step == 0) return (i, code);
      // The mask reads an annotation's other lines too, or a `/*` opened on
      // its first line and closed on a later one stays open to the end.
      for (var j = i + 1; j < i + step; j++) {
        mask.mask(lines[j]);
      }
      i += step;
    }
    return (i, '');
  }

  // Whether a directive begins at [index], looking past the comment lines
  // that belong to it. Decides whether a header line above is ours — and a
  // header followed by a note about the import below it is still ours.
  //
  // The lookahead deliberately ignores [attachComments]. A plain `//` comment
  // sitting between one of our own headers and a directive is a shape only a
  // previous `attachComments: true` run writes, so refusing to look past it
  // when the option is off cost that block its header: the old one stayed
  // behind as body text, a second copy was regenerated above the import, and
  // the comment was orphaned under the duplicate. The next run read that as
  // already sorted, so the file never healed — switching the option off once
  // corrupted the block permanently.
  //
  // An annotation travels with the directive below it (see the loop), so a
  // header above `@Deprecated(…) import …` is ours as well. So is one with a
  // blank line or a `///` under it: deleting a group's only import leaves its
  // header above the blank line that closed the group, and stopping there
  // kept it as text while a second copy was written (#116). A `/* */` line
  // too: one between an annotation and its import moves with them (#121).
  bool directiveFollows(int index) => startsDirective(pastNotes(index).$2);

  // Whether a directive begins at [index], past `// ignore:` lines only.
  bool directiveBelow(int index) {
    while (index < lines.length && _isIgnorePragma(lines[index])) {
      index++;
    }
    return index < lines.length && startsDirective(lines[index]);
  }

  bool noDirectives() =>
      imports.isEmpty &&
      exports.isEmpty &&
      flatImports.isEmpty &&
      flatExports.isEmpty;

  // The header at [index], ours, with nothing under it but the code: the last
  // group lost its last import (#116). Only right below the block, and not
  // above an export, past blank lines, notes and annotations: a block that
  // without [sortExports] is not ours. Only a `… imports:` label too: a tier named `Firebase` must not take
  // a `// Firebase` note off the code below the block.
  bool groupEmptied(int index) {
    final header = lines[index].trimRight();
    if (!header.endsWith(' imports:') && !header.endsWith(' exports:') ||
        noDirectives() ||
        afterLines.any((line) => line.trim().isNotEmpty)) {
      return false;
    }
    // Past an annotation or a note too: under one, `// Package exports:` was
    // taken for emptied and dropped, while `// Project exports:` stayed, and
    // a run with sort_exports put it back (#163).
    return !_opensExport.hasMatch(_leadingCode(pastNotes(index + 1).$2));
  }

  void classify(_Directive directive) {
    final isExport = directive.isExport;
    if (flat) {
      (isExport ? flatExports : flatImports).add(directive);
      return;
    }
    final bucket = isExport ? exports : imports;
    final uri = directive.uri;
    if (uri.startsWith('dart:')) {
      bucket.dart.add(directive);
    } else if (uri.startsWith('package:flutter/')) {
      bucket.flutter.add(directive);
    } else if (uri.startsWith('package:$packageName/')) {
      if (testImports && _isTestDouble(uri, testImportPrefixes)) {
        bucket.testDoublePackageForm.add(directive);
      } else {
        bucket.projectPackageForm.add(directive);
      }
    } else if (uri.startsWith('package:')) {
      final tier = _matchTier(directive.code, customTiers);
      if (tier != null) {
        bucket.tiers[tier]!.add(directive);
      } else {
        bucket.package.add(directive);
      }
    } else if (testImports && _isTestDouble(uri, testImportPrefixes)) {
      bucket.testDoubleRelative.add(directive);
    } else {
      bucket.projectRelative.add(directive);
    }
  }

  // `package:<self>/…` and a path relative to this file name the same library,
  // and the two lints disagree on which to write: [relativeImports] turns the
  // first into the second, [packageImports] the second into the first. Left
  // alone when both are off, when the file's own location is unknown, when it
  // is an export and [rewriteExports] is off, or when the URI points anywhere
  // else — another package's `package:` URI has no relative form from here, and
  // a relative one that leaves `lib/` has no `package:` form.
  //
  // Every URI of the directive is rewritten, wherever its line breaks. This
  // used to replace the first URI on the first line only: an `import` whose
  // URI sat on the next line kept its text but took the new URI as its sort
  // key, so a `package:` import was filed among the relative ones; and a
  // conditional import came out half-rewritten.
  _Directive rewrite(_Directive directive) {
    final from = libRelativePath;
    if (from == null || !rewriteExports && directive.isExport) {
      return directive;
    }

    final prefix = 'package:$packageName/';
    if (relativeImports) {
      return _rewriteUris(
        directive,
        (uri) => uri.startsWith(prefix)
            ? _relativePath(from, uri.substring(prefix.length))
            : null,
      );
    }
    if (packageImports) {
      return _rewriteUris(directive, (uri) {
        final path = _resolveInLib(from, uri);
        return path == null ? null : '$prefix$path';
      });
    }
    return directive;
  }

  // The directives kept so far, by signature, for [removeDuplicates].
  final seen = <String, _Directive>{};
  // What each kept directive already carries above its pragmas: its own pieces
  // and those merged in. Re-cut, two carried notes would read as one (#88).
  // With how many of its last lines the merged ones go above.
  final carried = <_Directive, (Set<String>, int)>{};
  var duplicatesRemoved = 0;

  // A directive on the line a `/* */` closes on is one all the same: it gets
  // a line of its own, under the comment's end (#197). Split before the loop:
  // its look-ahead from an annotation above the comment reads that line too.
  final splits = <int>[];
  final splitter = _SourceScanner();
  for (var i = 0; i < lines.length; i++) {
    final code = splitter.codeStart(lines[i]);
    if (code != null && code > 0 && startsDirective(lines[i].substring(code))) {
      lines.insert(i + 1, lines[i].substring(code));
      lines[i] = lines[i].substring(0, code).trimRight();
      splits.add(i);
    } else if (splitter.commentEnd(lines[i]) case final end?) {
      // So is an annotation or an `// ignore:` there, when a directive
      // follows: left on the comment's line, it stayed below the block and
      // its import moved away (#212).
      final rest = lines[i].substring(end).trimLeft();
      if (rest.startsWith('@') || _isIgnorePragma(rest)) {
        lines.insert(i + 1, rest);
        if (directiveFollows(i + 1)) {
          lines[i] = lines[i].substring(0, end).trimRight();
          splits.add(i);
        } else {
          lines.removeAt(i + 1);
        }
      }
    }
    splitter.consume(lines[i]);
  }

  final scanner = _SourceScanner();
  // Whether a header of ours has been stripped: the block has begun even
  // though no directive has been read yet.
  var headerStripped = false;
  // Whether a `library` directive has been read (see `inBlock`).
  var libraryRead = false;
  var order = 0;
  var index = 0;
  // Where the last look-ahead below stopped without finding a directive. One
  // from any line before it stops there too, so it is not walked again: a run
  // of N comment lines under --attach-comments cost N²/2 steps (#162).
  var noDirectiveBefore = 0;
  // Where the lines since the last directive begin in [afterLines]: a
  // directive ends its own comments, so they begin in code.
  var gapStart = 0;

  while (index < lines.length) {
    final line = lines[index];

    // Only a line that *begins* in executable code can be a directive or a
    // header of ours. Inside a string literal or a `/* */` block it is text,
    // and moving it would change what the file means.
    if (scanner.startsInCode) {
      // A header we wrote on an earlier run: drop it, the emitter re-adds it.
      // Trimmed, so one written with trailing whitespace before #108 is too.
      if (strippable.contains(line.trimRight()) &&
          (directiveFollows(index + 1) || groupEmptied(index))) {
        headerStripped = true;
        scanner.consume(line);
        index++;
        continue;
      }

      // A comment written directly above a directive explains it, so it moves
      // with it. `// ignore:` has to, or the suppression is switched off; a
      // plain note has to as well, or it ends up below the sorted block,
      // explaining whatever now follows it.
      //
      // Only once the block has started: a comment above the *first* directive
      // is the file's own header — a licence, a `// Dart imports:` of ours —
      // and belongs at the top, where it was.
      //
      // Once our own header has been stripped the block has begun, though.
      // Reading only "no directive yet" took the note a previous run wrote
      // under `// Dart imports:` for the file's header, moved it to the top,
      // and the file changed again on every second run.
      //
      // An annotation (`@Deprecated(…)`) belongs to the directive below it the
      // same way, and has to move with it: left behind, it annotated whatever
      // came after the block — `main()`, or nothing at all, which does not
      // compile. Above the first directive it stays where it is: `test` reads
      // a `@TestOn` there as the library's own. Not past a `library`
      // directive: the library's annotations go on that one, so this one is
      // the import's (#343).
      final inBlock = headerStripped || libraryRead || !noDirectives();
      final attaching = attachComments && inBlock;
      var start = index;
      // An annotation attaches to the next directive past any blank line or
      // comment, so whatever carries no code between the two goes with both,
      // the option on or off: stopping there left the annotation behind to
      // annotate main() (#117, #121).
      var annotated = false;
      // Fed every line, so a `/* */` over several lines reads as one comment.
      final mask = _CommentMask();
      while (index >= noDirectiveBefore && start < lines.length) {
        final current = lines[start];
        // A line inside a `/* */` is that comment, blank or not (#123).
        final inComment = mask.inComment;
        final noCode = mask.mask(current).trim().isEmpty;
        // A `/* */` on one line right above a directive, past its
        // `// ignore:` lines, is where `dart format` puts one written in front
        // of it: still the directive's, the option on or off (#347).
        final ownLine = inBlock &&
            !inComment &&
            !mask.inComment &&
            current.trimLeft().startsWith('/*') &&
            _isAttachedComment(current) &&
            directiveBelow(start + 1);
        // `dart format` wraps a long annotation over several lines (#49).
        // A header of ours is never part of a note: taken along, it was
        // written once more above the import the note sat on (#115).
        final step = _isIgnorePragma(current) ||
                (noCode &&
                    (annotated ||
                        ownLine ||
                        attaching &&
                            (inComment || _isAttachedComment(current))) &&
                    (inComment || !strippable.contains(current.trimRight())))
            ? 1
            : inBlock && current.trimLeft().startsWith('@')
                ? _annotationSpan(lines, start)
                : 0;
        if (step == 0) break;
        // An `@` inside a comment is text, not an annotation.
        annotated = annotated || !noCode && current.trimLeft().startsWith('@');
        // The mask reads an annotation's other lines too: a `/*` opened on its
        // first line and closed on a later one read as open to the end of the
        // file, and the annotation was left behind.
        for (var i = start + 1; i < start + step; i++) {
          mask.mask(lines[i]);
        }
        start += step;
      }

      if (start < lines.length && startsDirective(lines[start])) {
        final (span, end) = _scanDirective(lines, start);
        // A directive that never ends is a syntax error. The file is left as
        // it is, as `dart format` leaves it: read on, the code below it was
        // sorted into the imports (#160). Only at column 0: an indented
        // `part = 'x';` is a local named `part`, and stays code (#148).
        if (span == 0 && _anyDirective.hasMatch(lines[start])) {
          return ImportSortData('${input.join('\n')}\n', false,
              unterminatedAt:
                  start + 1 - splits.where((at) => at < start).length);
        }
        // Code after its `;` gets a line of its own: moved with the
        // directive, `void main() {}` landed among the imports (#256).
        final last = start + span - 1;
        if (span > 0 && _leadingCode(lines[last].substring(end)).isNotEmpty) {
          // An `// ignore:` right above covered that code too, so it goes
          // along: kept with the directive alone, a second import on the
          // line lost it.
          final pragmas = [
            if (span == 1)
              for (var p = start;
                  p > index && _isIgnorePragma(lines[p - 1]);
                  p--)
                lines[p - 1],
          ].reversed;
          final moved = [...pragmas, lines[last].substring(end).trimLeft()];
          lines.insertAll(last + 1, moved);
          lines[last] = lines[last].substring(0, end).trimRight();
          splits.addAll([for (final _ in moved) last]);
        }
        final body = lines.sublist(start, start + span);
        // The first URI anywhere in the body, not on the first line only:
        // `import` followed by the URI on the next line is legal Dart.
        final uri = _directiveTargets(body).firstOrNull;
        if (uri != null) {
          // Written back at column 0, as `dart format` writes it (#148), and
          // a `/* */` in front of it on a line of its own above it, as
          // `dart format` writes that too (#347). A doc comment stays put.
          final codeAt = body[0].length - _leadingCode(body[0]).length;
          final note = body[0].substring(0, codeAt).trim();
          final split = _isAttachedComment(note);
          body[0] = split ? body[0].substring(codeAt) : body[0].trimLeft();
          // A doc comment or an `// ignore_for_file:` above it, past any
          // plain comment, belongs to no directive. Left below the block,
          // the doc comment documented the first declaration (#164, #210):
          // it goes above the block, with the file's own comments.
          final at = beforeLines.length;
          // Last first, each inserted at [at]: removing a later run leaves
          // the indices of the earlier ones as they were (#193).
          for (final run in _fileComments(afterLines, gapStart)) {
            beforeLines.insertAll(at, afterLines.sublist(run.$1, run.$2));
            afterLines.removeRange(run.$1, run.$2);
          }
          // The blank lines above it separated directives. Left below a
          // comment between them, they piled up under the block (#165).
          while (afterLines.lastOrNull?.trim().isEmpty ?? false) {
            afterLines.removeLast();
          }
          // Rewrite first: a `package:` URI and its relative form are the
          // same import, and only look like duplicates once both are
          // written the same way.
          final directive = rewrite(
            _Directive(lines.sublist(index, start), body, uri, order++),
          );
          // Above its `// ignore:` lines, which stay right on the directive.
          if (split) directive.leading.insert(directive.pragmaStart, note);
          final kept = removeDuplicates
              ? seen.putIfAbsent(directive.signature, () => directive)
              : directive;
          if (!identical(kept, directive)) {
            duplicatesRemoved++;
            // Its annotations and notes go onto the kept copy, above that
            // one's pragmas, and with attach_comments off above its one-line
            // `/* */` notes too: each one once, however many copies carry it.
            var (have, tail) = carried[kept] ??
                (
                  {
                    for (final unit in _headUnits(
                        kept.leading.sublist(0, kept.pragmaStart)))
                      unit.join('\n'),
                  },
                  kept.leading.length -
                      (attachComments ? kept.pragmaStart : kept.blockNoteStart),
                );
            for (final unit in _headUnits(
                directive.leading.sublist(0, directive.pragmaStart))) {
              if (!have.add(unit.join('\n'))) continue;
              final at = kept.leading.length - tail;
              if (attachComments || !unit.every(_isWholeBlockNote)) {
                kept.leading.insertAll(at, unit);
                continue;
              }
              // Those notes share one line: of two lines, the next run read
              // only the lower one as the import's (#442).
              for (final note in unit.map((line) => line.trim())) {
                final last = kept.pragmaStart - 1;
                if (last < at) {
                  kept.leading.insert(at, note);
                  tail++;
                  continue;
                }
                final own = kept.leading[last].trim();
                if (own.contains(note)) continue;
                kept.leading[last] = note.contains(own) ? note : '$own $note';
              }
            }
            carried[kept] = (have, tail);
          } else {
            classify(directive);
          }
          // A directive can carry a `/*` or a string of its own, so the
          // scanner has to walk the lines the loop skips over.
          for (var i = index; i < start + span; i++) {
            scanner.consume(lines[i]);
          }
          index = start + span;
          gapStart = afterLines.length;
          continue;
        }
      }
      if (start > noDirectiveBefore) noDirectiveBefore = start;
    }

    if (scanner.startsInCode && _opensLibrary.hasMatch(_leadingCode(line))) {
      libraryRead = true;
    }
    (noDirectives() ? beforeLines : afterLines).add(line);
    scanner.consume(line);
    index++;
  }

  if (noDirectives()) {
    var joinedLines = input.join('\n');
    if (!joinedLines.endsWith('\n')) {
      joinedLines += '\n';
    }
    return ImportSortData(joinedLines, false);
  }

  if (beforeLines.isNotEmpty && beforeLines.last.trim().isEmpty) {
    beforeLines.removeLast();
  }

  final sortedLines = <String>[...beforeLines];
  if (beforeLines.isNotEmpty) {
    sortedLines.add('');
  }

  // An annotation on top annotates the first directive, and `dart format`
  // takes away any blank line between the two: written, it came back on
  // every sort (#333).
  void closeUnderAnnotation() {
    if (!_endsInAnnotation(sortedLines)) return;
    while (sortedLines.lastOrNull?.trim().isEmpty ?? false) {
      sortedLines.removeLast();
    }
  }

  closeUnderAnnotation();

  var hasPrevious = false;

  void addSeparator() {
    if (!noBlankLines && hasPrevious) sortedLines.add('');
  }

  // Headerless, the first directive's attached lines read as the file header
  // next run; write them there now (but `// ignore:`) so the sort settles.
  var bare = noComments || flat;
  void put(_Directive directive) {
    var leading = directive.leading;
    if (bare) {
      bare = false;
      final cut = directive.pragmaStart;
      if (cut > 0) {
        sortedLines.addAll(leading.take(cut));
        // A blank line under a note already parts it from the block.
        if (leading[cut - 1].trim().isNotEmpty) sortedLines.add('');
        closeUnderAnnotation();
        leading = leading.sublist(cut);
      }
    }
    sortedLines
      ..addAll(leading)
      ..addAll(directive.lines);
  }

  void emit(List<_Directive> directives) => directives.forEach(put);

  void emitGroup(List<_Directive> directives, String comment) {
    if (directives.isEmpty) return;
    addSeparator();
    if (!noComments) sortedLines.add(comment);
    _sortByUri(directives);
    emit(directives);
    hasPrevious = true;
  }

  // Since Dart 3.13 `dart format` puts a blank line between the `package:` and
  // relative sections. Without one, the two tools undo each other on every run
  // (issue #1), so [separateRelativeImports] emits it up front. Never fires
  // when blank lines are switched off.
  bool separateBefore(
    List<_Directive> packageForm,
    List<_Directive> relative,
  ) =>
      separateRelativeImports &&
      !noBlankLines &&
      packageForm.isNotEmpty &&
      relative.isNotEmpty;

  // Emits one group split into a package-form and a relative-form half that
  // share a single header: the project group, and the test-double group that
  // mirrors it.
  void emitSplitGroup(
    List<_Directive> packageForm,
    List<_Directive> relative,
    String comment, {
    required bool byFolder,
  }) {
    if (packageForm.isEmpty && relative.isEmpty) return;
    addSeparator();
    if (!noComments) sortedLines.add(comment);
    _sortByUri(packageForm);
    _sortByUri(relative);
    if (byFolder && !noBlankLines) {
      // Folder grouping already breaks at the package-form/relative-form
      // boundary (a relative URI can never start with `package:`), so the two
      // features never stack up two blank lines.
      //
      // One group per folder, in the order the folders first appear: a plain
      // URI sort puts `a/models/user.dart` between `a/models.dart` and
      // `a/widgets.dart`, and split `a/` in two (#165).
      final groups = <String, List<_Directive>>{};
      for (final directive in [...packageForm, ...relative]) {
        final key = _folderKey(directive.uri, groupProjectByFolderDepth);
        (groups[key] ??= []).add(directive);
      }
      for (final (index, group) in groups.values.indexed) {
        if (index > 0) sortedLines.add('');
        group.forEach(put);
      }
    } else {
      emit(packageForm);
      if (separateBefore(packageForm, relative)) sortedLines.add('');
      emit(relative);
    }
    hasPrevious = true;
  }

  void emitBlock(_Buckets bucket, String noun) {
    if (bucket.isEmpty) return;
    emitGroup(bucket.dart, groupComment('Dart', '🎯', noun));
    emitGroup(bucket.flutter, groupComment('Flutter', '🐦', noun));
    emitGroup(bucket.package, groupComment('Package', '📦', noun));
    for (final tier in customTiers) {
      emitGroup(bucket.tiers[tier]!, tierComment(tier));
    }
    emitSplitGroup(
      bucket.projectPackageForm,
      bucket.projectRelative,
      groupComment('Project', '🌎', noun),
      byFolder: groupByFolder,
    );
    emitSplitGroup(
      bucket.testDoublePackageForm,
      bucket.testDoubleRelative,
      groupComment('Test', '🧪', noun),
      byFolder: false,
    );
  }

  // One run per section, with a blank line where the section changes — which
  // is exactly where `dart format` 3.13+ puts one. Emitting none left the
  // formatter adding all three and the next run taking them away again, so
  // `--flat` fought the formatter on every single run (issue #1, in the one
  // mode that had no separator at all). `--no-blank-lines` still gives the
  // tight run: the lint reads order, not spacing.
  void emitBySection(List<_Directive> directives) {
    int? previous;
    for (final directive in directives) {
      final section = _section(directive.uri);
      if (previous != null && section != previous && !noBlankLines) {
        sortedLines.add('');
      }
      put(directive);
      previous = section;
    }
  }

  if (flat) {
    // `directives_ordering` wants one alphabetical run per section, exports
    // in their own block below the imports. No headers: a comment between two
    // runs the lint considers one section would be a lie about the structure.
    _sortFlatly(flatImports);
    _sortFlatly(flatExports);
    emitBySection(flatImports);
    if (flatImports.isNotEmpty && flatExports.isNotEmpty && !noBlankLines) {
      sortedLines.add('');
    }
    emitBySection(flatExports);
  } else {
    emitBlock(imports, 'imports');
    emitBlock(exports, 'exports');
  }

  // Everything below the directive block, with the blank lines that separated
  // it from the directives dropped — the emitter re-adds exactly one.
  final trailing = <String>[];
  var addedCode = false;
  for (final line in afterLines) {
    // A line of spaces is as blank as an empty one: counting it as code left
    // a barrel ending on blank lines, the issue #6 shape.
    if (line.trim().isNotEmpty) {
      trailing.add(line);
      addedCode = true;
    } else if (addedCode) {
      trailing.add(line);
    }
  }

  // A barrel file ends on its last directive. Emitting the separator anyway
  // left a blank line below it, which `dart format` then strips right back
  // out — so the two tools undid each other on every run (issue #6).
  if (trailing.isNotEmpty) {
    sortedLines
      ..add('')
      ..addAll(trailing);
  }
  sortedLines.add('');

  final sortedFile = sortedLines.join('\n');
  final original = '${input.join('\n')}\n';

  if (original == sortedFile) {
    return ImportSortData(original, false);
  }

  return ImportSortData(sortedFile, true, duplicatesRemoved: duplicatesRemoved);
}

/// Every `import`, `export` and `part` URI in [lines], in source order.
///
/// Shares the sorter's scanner, so a directive inside a `/* */` block or a
/// string literal is text here too — the import graph should not grow an edge
/// from code that was commented out.
///
/// `part` counts: a part file is never imported, only parted, and leaving the
/// directive out would make every generated `.g.dart` look unreferenced.
List<String> directiveUris(List<String> lines) => [
      for (final (_, body) in _fileDirectives(lines))
        // `part of` points the other way. Its words may be split by any
        // whitespace, a line break or a comment too: `startsWith('part of')`
        // made a part file import its owner, a phantom cycle (#118, #158).
        if (!_isPartOf(body)) ..._directiveTargets(body),
    ];

/// Each directive [directiveUris] reads in [lines]: the line it starts on,
/// counted from 1, its source on one line without comments, and its URIs. What
/// `--why` prints for each step of a chain (#305).
List<({int line, String source, List<String> uris})> directiveSources(
  List<String> lines,
) =>
    [
      for (final (start, body) in _fileDirectives(lines))
        if (!_isPartOf(body))
          (
            line: start + 1,
            source: _Directive(const [], body, '', 0)
                .code
                .trim()
                .replaceAll(RegExp(r'\s+'), ' '),
            uris: _directiveTargets(body),
          ),
    ];

/// The URI of each `part` directive in [lines], `part of` aside: the files a
/// single-file `--move` takes along when they sit in its folder (#279), and
/// so the files `--report` checks before it suggests that move.
List<String> partUris(List<String> lines) => [
      for (final (_, body) in _fileDirectives(lines))
        if (_leadingCode(body.first).startsWith('part') && !_isPartOf(body))
          ..._directiveTargets(body),
    ];

/// What [lines] says before its first declaration (#313): the lines up to the
/// end of its last directive, which [partUris] and [exportUris] read as the
/// whole file would, and whether it is a `part of` another file. Cheap, where
/// reading the declarations of a file is not: it stops at the first one.
({List<String> lines, bool isPart}) directiveHead(List<String> lines) {
  var end = 0;
  var isPart = false;
  for (final (start, body) in _fileDirectives(lines)) {
    end = start + body.length;
    if (_isPartOf(body)) isPart = true;
  }
  return (lines: lines.sublist(0, end), isPart: isPart);
}

/// The URIs of the `import` directives in [lines]: the files whose names the
/// file can use, which an `export` does not give it (#388).
List<String> importUris(List<String> lines) => [
      for (final (_, body) in _fileDirectives(lines))
        if (_leadingCode(body.first).startsWith('import'))
          ..._directiveTargets(body),
    ];

/// The `import` directives in [lines], each as its lines, under the
/// `// ignore:` ones right above it: what `--extract` copies (#312).
List<List<String>> importDirectives(List<String> lines) => [
      for (final (start, body) in _fileDirectives(lines))
        if (_leadingCode(body.first).startsWith('import'))
          [
            ...lines
                .take(start)
                .toList()
                .reversed
                .takeWhile(_isIgnorePragma)
                .toList()
                .reversed,
            ...body,
          ],
    ];

/// The URIs of the `export` directives in [lines] that pass [name] on: none
/// of their `show` lists leaves it out, and no `hide` names it. The project
/// files a barrel re-exports [name] from (#296).
List<String> exportUris(List<String> lines, String name) => [
      for (final (_, body) in _fileDirectives(lines))
        if (_leadingCode(body.first).startsWith('export') &&
            _passesOn(body, name))
          ..._directiveTargets(body),
    ];

/// Whether the `show` and `hide` combinators of the directive [body] let
/// [name] through. Each filters what the one before it let through.
bool _passesOn(List<String> body, String name) {
  String? combinator;
  var named = false;
  bool lets() => combinator == null || named == (combinator == 'show');
  for (final token in _token.allMatches(_clauses(body))) {
    final word = token[0]!;
    if (word == 'show' || word == 'hide') {
      if (!lets()) return false;
      combinator = word;
      named = false;
    } else if (word == name) {
      named = true;
    }
  }
  return lets();
}

/// The directive [body] with its comments, strings and `if (…)` conditions
/// blanked: its keywords and the names after them, each where it was.
String _clauses(List<String> body) {
  final mask = _CommentMask();
  return body
      .map(mask.mask)
      .join('\n')
      .replaceAllMapped(_stringLiteral, _blank)
      .replaceAllMapped(_condition, _blank);
}

String _blank(Match match) => match[0]!.replaceAll(RegExp(r'[^\n]'), ' ');

/// The `import` and `export` directives in [lines] that let [name] through,
/// each with its URIs, whether it is an `export`, its `as` prefix, and the
/// lines, from 1, where its `show` names it. How a file gets the name
/// `--uses` asks about (#309).
List<({List<String> uris, bool isExport, String? prefix, List<int> lines})>
    directivesGiving(List<String> lines, String name) => [
          for (final (start, body) in _fileDirectives(lines))
            if (!_leadingCode(body.first).startsWith('part') &&
                _passesOn(body, name))
              (
                uris: _directiveTargets(body),
                isExport: _leadingCode(body.first).startsWith('export'),
                prefix: _prefix.firstMatch(_clauses(body))?[1],
                lines: [
                  for (final line in _linesWith(_mention(name), _clauses(body)))
                    start + line,
                ],
              ),
        ];

final _prefix = RegExp(r'\bas\s+([\w$]+)');

/// The lines of [lines], from 1, whose code below the directives mentions
/// [name] as a whole word (#309): outside comments and strings, though the
/// code a string interpolates counts. Read bare when [prefixes] holds null, and
/// as `p.name` for each prefix `p` it holds. The name after any other `.` is a
/// member or another library's, so it does not count.
List<int> mentions(List<String> lines, String name, Set<String?> prefixes) {
  if (prefixes.isEmpty || !lines.any((line) => line.contains(name))) return [];
  final code = _code(lines, nested: true);
  for (final (start, body) in _fileDirectives(lines)) {
    for (final (i, line) in body.indexed) {
      code[start + i] =
          ' ' * line.length + code[start + i].substring(line.length);
    }
  }
  return _linesWith(_mention(name, prefixes), code.join('\n'));
}

/// [lines], a file whose directives reach the one `--extract` takes [name]
/// from, once the name is in a file of its own (#312): [target] gives the URI
/// of that file for a URI of the source file, and null for any other.
///
/// Each `export` that passes the name on, and each `import` that does and is
/// used for it, gets one beside it for the new file, with the same prefix, and
/// with a `show` when it had one. [uses] says whether the file needs the name
/// from an import with that prefix (null for none); a `show` that names it
/// always counts. The name leaves the `show` or `hide` it was in, and a
/// directive that showed nothing else is aimed at the new file instead.
///
/// One with no second directive to write, a conditional or a deferred one, is
/// left as it is and goes to [refuse], with its line and which it is.
List<String> followExtracted(
  List<String> lines,
  String name, {
  required String? Function(String uri) target,
  required bool Function(String? prefix) uses,
  required void Function(int line, String kind) refuse,
}) {
  final out = [...lines];
  // Last first, as in [rewriteUris].
  for (final (start, body) in _fileDirectives(lines).toList().reversed) {
    final lead = _leadingCode(body.first);
    final uris = _directiveTargets(body);
    final uri = uris.map(target).whereType<String>().firstOrNull;
    if (lead.startsWith('part') || uri == null) continue;
    final clauses = _clauses(body);
    final prefix = _prefix.firstMatch(clauses)?[1];
    final named = _mention(name).hasMatch(clauses);
    final isExport = lead.startsWith('export');
    final gives = _passesOn(body, name) && (isExport || named || uses(prefix));
    final deferred = RegExp(r'\bdeferred\s+as\b').hasMatch(clauses);
    if (uris.length > 1 || deferred) {
      if (gives) refuse(start + 1, deferred ? 'deferred' : 'conditional');
      continue;
    }
    if (!gives && !named) continue;
    final kept = _withoutName(body, clauses, name);
    if (kept == null) {
      if (gives) _putBack(out, start, body, _rewriteLines(body, target)!);
      continue;
    }
    // What follows the directive's `;`: code there goes below the new one, or
    // the new one would be below a declaration. A comment stays.
    final rest = out[start + body.length - 1].substring(body.last.length);
    _putBack(out, start, body, kept);
    if (!gives) continue;
    final quote = _uriPattern.firstMatch(body.join('\n'))![0]![0];
    final added = '${isExport ? 'export' : 'import'} $quote$uri$quote'
        '${prefix == null ? '' : ' as $prefix'}'
        '${named ? ' show $name' : ''};';
    final last = start + kept.length - 1;
    if (_leadingCode(rest).trim().isEmpty) {
      out.insert(last + 1, '$added${rest.endsWith('\r') ? '\r' : ''}');
    } else {
      out[last] = out[last].substring(0, out[last].length - rest.length);
      out.insert(last + 1, '$added$rest');
    }
  }
  return out;
}

/// [lines] with [name] hidden from each `export`, and with [imports] from each
/// import with no prefix, that passes it on and has a URI that [gives] it: a
/// declaration of the file won over both, and once `--extract` has it in a file
/// of its own, the two would be ambiguous, here or in whoever imports this one.
List<String> hideName(
  List<String> lines,
  String name,
  bool Function(String uri) gives, {
  bool imports = true,
}) {
  final out = [...lines];
  // Last first, as in [rewriteUris].
  for (final (start, body) in _fileDirectives(lines).toList().reversed) {
    final clauses = _clauses(body);
    final lead = _leadingCode(body.first);
    if (lead.startsWith('part') ||
        lead.startsWith('import') && (!imports || _prefix.hasMatch(clauses)) ||
        !_passesOn(body, name) ||
        !_directiveTargets(body).any(gives)) {
      continue;
    }
    final shown = _mention(name).hasMatch(clauses)
        ? _withoutName(body, clauses, name)
        : null;
    final last = _combinator.allMatches(clauses).lastOrNull;
    final hides = last?[1] == 'hide';
    final at = hides ? last!.end : clauses.lastIndexOf(';');
    _putBack(
        out,
        start,
        body,
        shown ??
            body
                .join('\n')
                .replaceRange(at, at, hides ? ', $name' : ' hide $name')
                .split('\n'));
  }
  return out;
}

/// The directive [body], whose [clauses] are [_clauses]'s, with [name] out of
/// its `show` and `hide` lists, or null when a `show` had nothing else.
List<String>? _withoutName(List<String> body, String clauses, String name) {
  var text = body.join('\n');
  for (final list in _combinator.allMatches(clauses).toList().reversed) {
    final from = list.end - list[2]!.length;
    final names = RegExp(r'[\w$]+').allMatches(list[2]!).toList();
    final at = names.indexWhere((match) => match[0] == name);
    if (at < 0) continue;
    if (names.length == 1) {
      if (list[1] == 'show') return null;
      // The line break of a `//` above stays, or the `;` would be in it.
      final before = text.substring(0, list.start).trimRight();
      final start =
          before.split('\n').last.contains('//') ? list.start : before.length;
      text = text.replaceRange(start, list.end, '');
    } else {
      // With the comma after it, or before it when it is the last.
      final last = at + 1 == names.length;
      text = text.replaceRange(
          from + (last ? names[at - 1].end : names[at].start),
          from + (last ? names[at].end : names[at + 1].start),
          '');
    }
  }
  return text.split('\n');
}

final _combinator = RegExp(r'\b(show|hide)\s+([\w$]+(?:\s*,\s*[\w$]+)*)');

/// Matches [name] as `mentions` reads it. A `...` before it is a spread, not a
/// member access.
RegExp _mention(String name, [Set<String?> prefixes = const {null}]) {
  final before = [
    for (final prefix in prefixes)
      prefix == null ? '' : '${RegExp.escape(prefix)}\\s*\\.\\s*',
  ].join('|');
  return RegExp(r'(?<![\w$])(?<!(?<!\.\.)\.\s*)'
      '(?:$before)${RegExp.escape(name)}'
      r'(?![\w$])');
}

/// The lines of [text], from 1, where a match of [pattern] ends, each once.
List<int> _linesWith(RegExp pattern, String text) {
  final found = <int>{};
  var line = 1;
  var read = 0;
  for (final match in pattern.allMatches(text)) {
    line += '\n'.allMatches(text.substring(read, match.end)).length;
    read = match.end;
    found.add(line);
  }
  return found.toList();
}

/// [lines] with all but their top-level code blanked to spaces: comments,
/// strings, and what is inside each `{}`, `()` and `[]`, whose brackets
/// stay. Each line keeps its length. What the declaration reader reads (#296).
/// A `#!` script line, which Dart allows only first, is blanked too.
List<String> topLevelCode(List<String> lines) => _code(lines, nested: false);

/// [lines] with all but their code blanked to spaces: comments and strings,
/// though not what a string interpolates.
List<String> allCode(List<String> lines) => _code(lines, nested: true);

/// [topLevelCode], or with [nested] all the code: what is inside brackets and
/// what a string interpolates too.
List<String> _code(List<String> lines, {required bool nested}) {
  final scanner = _SourceScanner();
  final code = <String>[];
  for (final (index, line) in lines.indexed) {
    if (index == 0 && line.startsWith('#!')) {
      code.add(' ' * line.length);
      continue;
    }
    final buffer = StringBuffer();
    scanner.consume(line, buffer, nested);
    code.add('$buffer');
  }
  return code;
}

/// [lines] with the whole directive lines [imports] put where Dart takes an
/// import, for the sort to file them (#297): under the last `import` or
/// `export`; else under the `library` directive; else above the first
/// declaration and the comments right above it, so a header parted from it by
/// a blank line stays on top.
List<String> addImports(List<String> lines, List<String> imports) {
  final last = _fileDirectives(lines)
      .where((d) => !_leadingCode(d.$2.first).startsWith('part'))
      .lastOrNull;
  var at = last == null ? -1 : last.$1 + last.$2.length;
  if (at < 0) {
    final code = topLevelCode(lines);
    final library =
        code.indexWhere((line) => _opensLibrary.hasMatch(line.trimLeft()));
    if (library >= 0) {
      at = code.indexWhere((line) => line.contains(';'), library) + 1;
      if (at == 0) at = lines.length;
    } else {
      at = code.indexWhere((line) => line.trim().isNotEmpty);
      if (at < 0) at = lines.length;
      at = commentsAbove(lines, at);
    }
  }
  return [...lines.take(at), ...imports, ...lines.skip(at)];
}

/// The first of the comment lines right above line [at] of [lines], or [at]
/// when there is none. A blank line parts a comment from what is below it, and
/// nothing above line [floor] is read, nor a `#!` line.
int commentsAbove(List<String> lines, int at, [int floor = 0]) {
  // Whether each line begins outside a `/* */`, where a blank line is one
  // between the comment and the declaration.
  final scanner = _SourceScanner();
  final inCode = <bool>[];
  for (final (index, line) in lines.indexed) {
    inCode.add(scanner.startsInCode);
    if (index > 0 || !line.startsWith('#!')) scanner.consume(line);
  }
  if (floor == 0 && lines.isNotEmpty && lines.first.startsWith('#!')) floor = 1;
  while (at > floor && (lines[at - 1].trim().isNotEmpty || !inCode[at - 1])) {
    at--;
  }
  return at;
}

/// Whether [lines] only export: one `export` directive at least, and no code
/// but `export` and `library` directives. Such a barrel is a feature's public
/// face, imported from outside by design, so `--report` never suggests moving
/// it (#139).
bool onlyExports(List<String> lines) {
  final directives = _fileDirectives(lines).toList();
  if (directives.isEmpty ||
      directives.any((d) => !_leadingCode(d.$2.first).startsWith('export'))) {
    return false;
  }
  // Where the code past the directives begins on each of their lines: a body
  // ends at its `;`, and `void main() {}` after it is code (#256).
  final pastDirectives = {
    for (final (start, body) in directives)
      for (final (i, line) in body.indexed) start + i: line.length,
  };
  final scanner = _SourceScanner();
  for (final (index, line) in lines.indexed) {
    final at = scanner.codeStart(line);
    if (at != null) {
      final code = _leadingCode(line.substring(pastDirectives[index] ?? at));
      if (code.isNotEmpty && !code.startsWith(RegExp(r'library\b'))) {
        return false;
      }
    }
    scanner.consume(line);
  }
  return true;
}

/// [lines], the source of the project file [file], with its directive URIs
/// rewritten for `--move` and `--moves`: [moves] maps each moved path to its
/// new one. All are project-relative paths, as [resolveUri] reads them, and
/// [packageName] and [packages] are what it resolves with.
///
/// Every URI that resolves to a moved file — in an `import`, an `export`, a
/// `part`, a `part of`, each target of a conditional import — now points at
/// its new path. When [file] moves itself, its other URIs are rewritten too,
/// so each still reaches the same file from its new folder. A URI between two
/// moved files is written once, from [file]'s new folder to its target's new
/// path. A folder's path in [moves] moves every path under it, one that does
/// not exist yet too: a `part` build_runner has not written (#280).
///
/// A URI keeps the form it was written in: relative stays relative,
/// `package:` stays `package:`, root-relative (`/x.dart`) stays root-relative
/// while its target stays in the same `lib/`. A target in a `lib/` the file
/// is not in — another package's, or its own from `test/` — is reached by
/// `package:`: a relative path into it is a second name for the same library.
///
/// A URI that has to be re-aimed and that no URI can replace — from under
/// `lib/` to a file outside every `lib/` — is left as written, and its new
/// target goes to [unreachable] (#278).
List<String> rewriteForMoves(
  List<String> lines, {
  required String file,
  required Map<String, String> moves,
  required String packageName,
  Map<String, String> packages = const {},
  void Function(String target)? unreachable,
}) {
  String moved(String path) {
    if (moves[path] case final to?) return to;
    for (var cut = path.lastIndexOf('/');
        cut > 0;
        cut = path.lastIndexOf('/', cut - 1)) {
      if (moves[path.substring(0, cut)] case final to?) {
        return '$to${path.substring(cut)}';
      }
    }
    return path;
  }

  final at = moved(file);

  String? retarget(String uri) {
    // A conditional import's `== 'true'` is quoted too, and is not a path.
    if (!uri.endsWith('.dart')) return null;
    final was = resolveUri(uri,
            from: file, packageName: packageName, packages: packages) ??
        (at != file ? _climbing(file, uri) : null);
    if (was == null) return null;
    final target = moved(was);
    if (target == was && at == file) return null;

    final rewritten = importUri(at, target,
            packageName: packageName,
            packages: packages,
            package: uri.startsWith('package:')) ??
        (libraryRoot(file, packages) != null &&
                libraryRoot(was, packages) == null
            ? _relativePath(at, target)
            : null);
    if (rewritten == null) unreachable?.call(target);
    // Root-relative stays so while the target is in the file's own lib/.
    final lib = libraryRoot(target, packages);
    if (uri.startsWith('/') &&
        lib != null &&
        rewritten != null &&
        !rewritten.startsWith('package:')) {
      return '/${target.substring(lib.length)}';
    }
    return rewritten;
  }

  return rewriteUris(lines, retarget);
}

/// [lines] with each URI of their directives passed through [rewrite], which
/// returns the new one, or null to keep it as written.
List<String> rewriteUris(
  List<String> lines,
  String? Function(String uri) rewrite,
) {
  final out = [...lines];
  // Last first: a rewrite then never shifts a directive still to come on its
  // line (#256).
  for (final (start, body) in _fileDirectives(lines).toList().reversed) {
    final rewritten = _rewriteLines(body, rewrite);
    if (rewritten != null) _putBack(out, start, body, rewritten);
  }
  return out;
}

/// Puts [rewritten] in [out] in place of the directive [body], which
/// [_fileDirectives] read at [start]. What the body masks or cuts out goes
/// back: the end of a `/* */` on the first line (#197), and whatever follows
/// the `;` on the last (#256).
void _putBack(
  List<String> out,
  int start,
  List<String> body,
  List<String> rewritten,
) {
  final last = start + body.length - 1;
  final head = body.first.length - body.first.trimLeft().length;
  out.replaceRange(start, last + 1, [
    for (final (i, line) in rewritten.indexed)
      (i == 0 ? out[start].substring(0, head) + line.substring(head) : line) +
          (i == rewritten.length - 1
              ? out[last].substring(body.last.length)
              : ''),
  ]);
}

/// The URI [file] writes to reach the project file [target], both
/// project-relative paths as [resolveUri] reads them; null for an empty
/// [target], or for one no URI in [file] reaches.
///
/// A [target] in the `lib/` [file] is in is reached by a relative path, or by
/// `package:` when [package] asks for it. One in a `lib/` the file is not in —
/// another package's, or its own from `test/` — is reached by `package:`: a
/// relative path into it is a second name for the same library, and what
/// `avoid_relative_lib_imports` reports (#145). One outside every `lib/` has
/// no `package:` form, so it is reached by a relative path from a file
/// outside every `lib/` too, and by nothing from one under `lib/`: a relative
/// path there resolves against the file's `package:` URI, where `..` stops at
/// the package's `lib/` (#278, #342). One whose `package:` URI names another
/// package's file from [file], when two packages share a name, is reached by
/// a relative path (#250).
String? importUri(
  String file,
  String target, {
  required String packageName,
  Map<String, String> packages = const {},
  bool package = false,
}) {
  final lib = libraryRoot(target, packages);
  if (lib == null && libraryRoot(file, packages) != null) return null;
  if (lib != null) {
    final dir = lib == 'lib/' ? '' : lib.substring(0, lib.length - 5);
    // The package directory [file] belongs to; the root's is ''.
    final own = packages.keys.fold(
      '',
      (found, d) =>
          d.length > found.length && file.startsWith('$d/') ? d : found,
    );
    final uri =
        'package:${packages[dir] ?? packageName}/${target.substring(lib.length)}';
    // Two packages may share a name, and from [file] the URI then names the
    // other one's file (#250): only a relative path reaches this one.
    if ((package || own != dir || libraryRoot(file, packages) != lib) &&
        resolveUri(uri,
                from: file, packageName: packageName, packages: packages) ==
            target) {
      return quotable(uri);
    }
  }
  final path = _relativePath(file, target);
  return path == null ? null : quotable(path);
}

/// [uri] as it goes between quotes in Dart source: a `'` would end the string,
/// and a `$` begin an interpolation, which no directive allows. Dart decodes
/// both before it looks for the file.
String quotable(String uri) =>
    uri.replaceAll("'", '%27').replaceAll(r'$', '%24');

/// Every `import`, `export`, `part` and `part of` directive in [lines] that
/// begins in code, with the `// ignore:` lines above it skipped: the index of
/// its first line, and its lines.
///
/// Shares the sorter's scanner, so a directive inside a `/* */` block or a
/// string literal is text here too. One on the line a `/* */` closes on is
/// not (#197): the comment's end is masked to spaces in its first line.
///
/// Dart allows no directive below a declaration, so the reading stops at the
/// first line that begins one: reading on to the end of each file was most
/// of what every graph mode cost (#303). The code after a directive's `;` on
/// its line is still read (#256).
Iterable<(int, List<String>)> _fileDirectives(List<String> lines) sync* {
  // Masked in place, so the copy, not [lines].
  final view = [...lines];
  final scanner = _SourceScanner();
  var index = 0;
  // Whether view[index] is what follows a directive's `;` on its line.
  var rest = false;
  while (index < view.length) {
    final code = scanner.codeStart(lines[index]);
    if (code != null) {
      if (code > 0) view[index] = ' ' * code + view[index].substring(code);
      var start = index;
      while (start < view.length && _isIgnorePragma(view[start])) {
        start++;
      }
      final lead = start < view.length ? _leadingCode(view[start]) : '';
      if (!rest &&
          start == index &&
          lead.isNotEmpty &&
          scanner.startsDeclaration &&
          !_header.hasMatch(lead) &&
          !(index == 0 && lead.startsWith('#!'))) {
        return;
      }
      rest = false;
      if (start < view.length && _fileDirective.hasMatch(lead)) {
        final (span, end) = _scanDirective(view, start);
        if (span > 0) {
          // Cut at its `;`: a string in the code after it is no URI (#256).
          final last = start + span - 1;
          yield (
            start,
            [...view.sublist(start, last), view[last].substring(0, end)]
          );
          for (var i = index; i < last; i++) {
            scanner.consume(lines[i]);
          }
          index = last;
          // That code is read on, its line masked up to it: it may be
          // another directive.
          if (_leadingCode(view[last].substring(end)).isNotEmpty) {
            view[last] = ' ' * end + view[last].substring(end);
            rest = true;
            continue;
          }
          scanner.consume(lines[last]);
          index++;
          continue;
        }
      }
    }
    scanner.consume(lines[index]);
    index++;
  }
}

/// Whether [lines] open with the header a code generator writes, so the file
/// is the generator's to order: build_runner's `// GENERATED CODE - DO NOT
/// MODIFY BY HAND` (source_gen: injectable, auto_route, …), mockito's
/// `// Mocks generated by Mockito`, flutter_rust_bridge's `Generated by`
/// line or Pigeon's `// Autogenerated from Pigeon`. Sorted anyway, such a file
/// was written back by its generator, and `--exit-if-changed` failed after
/// every regeneration (#71, #436).
///
/// shortcut: only these headers, in the first five lines; add a generator's
/// own header when someone reports one.
bool isGenerated(List<String> lines) => lines.take(5).any((line) =>
    line.startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND') ||
    line.startsWith('// Mocks generated by Mockito') ||
    line.startsWith('// @generated by `flutter_rust_bridge`') ||
    // Without the `@`: flutter_rust_bridge 1.x and 2.0 to 2.3.
    line.startsWith('// Generated by `flutter_rust_bridge`') ||
    line.startsWith('// Autogenerated from Pigeon'));

/// Whether [lines] declare a top-level `main` — the mark of an entry point.
///
/// Matched on lines that begin in executable code at the top level, at any
/// indent, so a `main(` inside a comment, a string, or a class or function
/// body does not count. `void main()`, `Future<void> main() async`,
/// `dynamic main(List<String> args)` and a bare `main()` all do. Column 0
/// stood in for the top level, and an indented `main` made its file, and all
/// only it imports, dead (#189). On the line a `/* */` closes on, the code
/// after the `*/` is read the same way (#201).
bool declaresMain(List<String> lines) {
  // A match below has the word main on its line, and most files have none.
  if (!lines.any(_mainWord.hasMatch)) return false;
  final scanner = _SourceScanner();
  for (final line in lines) {
    final at = scanner.codeStart(line);
    // A comment in front hides nothing: `/* legacy */ void main()` (#218).
    final code = _leadingCode(line.substring(at ?? line.length));
    // A bare `main(` indented under a line that finished no declaration is a
    // call: `void run() =>` then `    main();`. At column 0 it counts as it
    // did before #189, so `main() {}` under an annotation still does. The
    // mask keeps the length, so code as long as the line starts at column 0.
    if (scanner.startsAtTopLevel &&
        _mainDeclaration.hasMatch(code) &&
        (code.length == line.length ||
            !code.startsWith('main') ||
            scanner.startsDeclaration)) {
      return true;
    }
    scanner.consume(line);
  }
  return false;
}

final _mainWord = RegExp(r'\bmain\b');

// `Future` and `FutureOr` may come without a type argument: `Future main()`
// declares an entry point as surely as `Future<void> main()` does.
final _mainDeclaration = RegExp(
  r'^(?:(?:Future(?:<[^>]*>)?|FutureOr(?:<[^>]*>)?|void|dynamic)\s+)?main\s*\(',
);

/// Matches the quoted URI of a directive — in group 1 when single-quoted, in
/// group 2 when double-quoted. A quote never closes a string opened by the
/// other kind: `"it's.dart"` is one URI, not `it`.
final _uriPattern = RegExp(r"'([^']+)'" '|' r'"([^"]+)"');

/// A run of [_uriPattern] strings with only whitespace, or a comment masked
/// to it, between them: adjacent strings, which Dart reads as one, so
/// `'src/' 'b.dart'` is `src/b.dart` (#336). A later one may be raw.
final _uriRun = RegExp('(?:${_uriPattern.pattern})'
    '(?:\\s*r?(?:${_uriPattern.pattern}))*');

/// The URI the run [match] of [_uriRun] names: its strings, joined.
String _uriOf(RegExpMatch match) => [
      for (final piece in _uriPattern.allMatches(match[0]!))
        piece.group(1) ?? piece.group(2)!,
    ].join();

/// Whether a line, read through [_leadingCode], opens an `import` / an
/// `export`.
///
/// The keyword may *end* the line — `import` with its URI on the next one is
/// legal Dart, and [_directiveTargets] reads the URI from anywhere in the body
/// precisely so that shape works — so it is matched up to whitespace or end of
/// line. `startsWith('import ')` missed it, and the directive slid out of the
/// sorted block: the failure the multi-line scanner exists to prevent. A quote
/// may follow it too: `import'dart:io';` is legal Dart (#345).
final _opensImport = RegExp(r'''^import(?=[\s'"]|$)''');
final _opensExport = RegExp(r'''^export(?=[\s'"]|$)''');
final _opensLibrary = RegExp(r'^library\b');

/// Whether [line], a line with no code on it, opens a note that belongs to the
/// directive below it: a `//` or a `/* */` comment, not a blank line. Only `//`
/// once, and a `/* why */` above an import was left below the block (#123).
bool _isAttachedComment(String line) =>
    line.trim().isNotEmpty && !_isFileComment(line);

/// Whether [line] is a `/* */` note and nothing else.
bool _isBlockNote(String line) =>
    line.trimLeft().startsWith('/*') &&
    _isAttachedComment(line) &&
    _leadingCode(line).isEmpty;

/// Whether [line] is a `/* */` note that also closes on it.
bool _isWholeBlockNote(String line) =>
    _isBlockNote(line) && !(_CommentMask()..mask(line)).inComment;

/// Whether [line] opens a comment that belongs to the file or to a
/// declaration, never to a directive: a doc comment, which documents the
/// declaration below it, and `// ignore_for_file:`, which applies to the whole
/// file and was glued under a group header (#164). The analyzer reads
/// `/// ignore:` as an `// ignore:`, so that one belongs to its directive
/// (#334); it takes any spaces before `ignore_for_file:`, but only two slashes.
bool _isFileComment(String line) {
  final trimmed = line.trimLeft();
  return trimmed.startsWith('///') && !_isIgnorePragma(trimmed) ||
      trimmed.startsWith('/**') ||
      _ignoreForFile.hasMatch(trimmed);
}

/// The runs of [lines], from [from] on, that are file comments
/// ([_isFileComment], a `/** */` whole), as `(start, end)` ranges, last first.
List<(int, int)> _fileComments(List<String> lines, int from) {
  // Whether each line begins inside a `/* */`. Such a line is that comment's
  // text: read as a file comment, it was cut out of it and the `/*` was left
  // open below the block (#208).
  final mask = _CommentMask();
  final inComment = <bool>[];
  final hasCode = <bool>[];
  for (var i = from; i < lines.length; i++) {
    inComment.add(mask.inComment);
    hasCode.add(mask.mask(lines[i]).trim().isNotEmpty);
  }

  final runs = <(int, int)>[];
  var end = lines.length;
  while (end > from) {
    final last = lines[end - 1];
    if (last.trim().isEmpty) {
      end--;
      continue;
    }
    // A comment over several lines is walked back to its opening.
    var start = end - 1;
    while (start > from && inComment[start - from]) {
      start--;
    }
    // A doc comment above code, in a file that does not compile yet,
    // documents that code.
    if (hasCode.sublist(start - from, end - from).contains(true)) break;
    // A plain comment under a file comment stays below the block. Stopping
    // there left the file comment below too, on the first declaration (#210).
    if (_isFileComment(lines[start])) runs.add((start, end));
    end = start;
  }
  return runs;
}

/// Whether [line] is an `// ignore:` pragma, which suppresses a lint on the
/// line below it and therefore belongs to the directive that follows.
///
/// `// ignore_for_file:` is deliberately excluded: it applies to the whole
/// file and conventionally opens it, so gluing it to an import would drag it
/// down under a group header.
///
/// Read as the analyzer reads it (`IgnoreInfo.isIgnoreComment`): two slashes
/// or more, any spaces, then `ignore:`. `//  ignore:` and `/// ignore:` were
/// left behind, and their import lost the suppression (#334).
bool _isIgnorePragma(String line) => _ignorePragma.hasMatch(line.trimLeft());

final _ignorePragma = RegExp('^//+ *ignore:');
final _ignoreForFile = RegExp('^// *ignore_for_file:');

/// How many lines the directive starting at [start] spans, and the column of
/// its last line right after its `;`: (0, 0) when it never terminates — the
/// caller then treats the line as ordinary source, which is what happened to
/// every multi-line directive before this scanner existed.
///
/// The `;` is looked for in the directive's code, with every comment masked
/// out: `import 'a.dart'; /* why */` used to end in `/`, never terminated, and
/// slid out of the sorted block. A block comment still open at that `;` keeps
/// the directive going until it closes, or the comment's tail would be left
/// behind as code; the column is then where the code after the comment's end
/// begins, or the end of that line.
(int, int) _scanDirective(List<String> lines, int start) {
  final mask = _CommentMask();
  final code = <String>[];
  var ended = false;
  for (var i = start; i < lines.length; i++) {
    // A directive never contains the start of another one. Meeting one means
    // the first never terminated, and it is better to give that one up than
    // to swallow the second into it.
    if (i > start && !mask.inComment && _startsDirectiveKeyword(lines[i])) {
      return (0, 0);
    }
    final masked = mask.mask(lines[i]);
    var after = 0;
    if (!ended) {
      // Strings blanked, not cut, so a column of the code is one of the line.
      final line =
          masked.replaceAllMapped(_stringLiteral, (m) => ' ' * m[0]!.length);
      after = line.indexOf(';') + 1;
      if (after == 0) {
        // No `;` yet. A line no directive holds, a `{` or a quote left open,
        // means it never comes. Stopping there and not after a number of
        // lines, a `show` list of any length ends (#346).
        if (!_directiveLine.hasMatch(line)) return (0, 0);
        code.add(line);
        continue;
      }
      // The directive is its code up to its first `;`. The code after it on
      // the line, `void main() => c();`, is not its own: read with it, the
      // directive never ended (#256). Nor is the `;` of a line of code below,
      // `print('hi');`: taken for it, the code in between was sorted into the
      // imports (#160).
      code.add(line.substring(0, after));
      if (!_isDirectiveCode(code.join('\n').replaceAll(_condition, ''))) {
        return (0, 0);
      }
      ended = true;
    }
    // The code past the `;`, or past the end of the comment that kept the
    // directive going, is not its own, comment open or not: kept in the
    // body, it was sorted into the imports.
    final next = masked.indexOf(RegExp(r'\S'), after);
    if (mask.inComment && next < 0) continue;
    return (
      i - start + 1,
      after > 0
          ? after
          : next < 0
              ? lines[i].length
              : next,
    );
  }
  return (0, 0);
}

/// Whether [code], a directive with its strings and `if (…)` conditions
/// taken out, holds only what one can: its keywords, `,`, `.`, `;`, and a name
/// after `as`, `show`, `hide`, `of`, `,` or `.`. A `{`, a call, a `=` or a
/// declaration (`late int x`) means its own `;` never came.
bool _isDirectiveCode(String code) {
  final tokens = [for (final m in _token.allMatches(code)) m[0]!];
  for (final (i, token) in tokens.indexed) {
    if (_directiveWords.contains(token) || '.,;'.contains(token)) continue;
    final named = i > 0 && _namePrecedes.contains(tokens[i - 1]);
    if (!named || !_name.hasMatch(token)) return false;
  }
  return true;
}

/// What a line of a directive can hold before its `;`, its strings and
/// comments blanked: names, `.`, `,`, and a condition's `(`, `==` and `)`.
final _directiveLine = RegExp(r'^[\w$\s.,()=]*$');

final _token = RegExp(r'[\w$]+|\S');
final _name = RegExp(r'^[\w$]+$');
const _directiveWords = {
  'import',
  'export',
  'part',
  'of',
  'as',
  'show',
  'hide',
  'deferred',
};
const _namePrecedes = {'as', 'show', 'hide', 'of', ',', '.'};

/// A conditional import's `if (dart.library.io)`, its string already out.
final _condition = RegExp(r'\bif\s*\([\w$\s.=]*\)');

/// How many lines the annotation opening at [lines]`[start]` spans: one for
/// `@override`, more once `dart format` wraps its arguments. 0 when its
/// parentheses never close, or when another directive starts before they do:
/// an annotation never contains one, the rule [_scanDirective] keeps too.
///
/// shortcut: a parenthesis inside a triple-quoted string that spans lines is
/// counted; read annotations with package:analyzer if that shape ever shows up.
int _annotationSpan(List<String> lines, int start) {
  final mask = _CommentMask();
  var depth = 0;
  for (var i = start; i < lines.length && i < start + _annotationLimit; i++) {
    if (i > start && !mask.inComment && _startsDirectiveKeyword(lines[i])) {
      return 0;
    }
    final code = mask.mask(lines[i]).replaceAll(_stringLiteral, '');
    depth += '('.allMatches(code).length - ')'.allMatches(code).length;
    if (depth <= 0) return i - start + 1;
  }
  return 0;
}

/// Whether the last code in [lines] is an annotation, with only comments and
/// blank lines under it.
bool _endsInAnnotation(List<String> lines) {
  final mask = _CommentMask();
  var annotation = false;
  for (var i = 0; i < lines.length; i++) {
    final code = mask.mask(lines[i]).trimLeft();
    if (code.isEmpty) continue;
    annotation = code.startsWith('@');
    if (!annotation) continue;
    // A wrapped annotation's other lines are that annotation too.
    final end = i + _annotationSpan(lines, i);
    while (i + 1 < end) {
      mask.mask(lines[++i]);
    }
  }
  return annotation;
}

/// [head], the lines above a directive's own pragmas, cut into what is merged
/// as one piece: an annotation however `dart format` wrapped it, or a note (a
/// run of comment lines), each with any `// ignore:` right above it. Line by
/// line, two wrapped annotations sharing a `)` line would lose it (#83), and a
/// note any line another note also has, a bare `//` included (#87).
Iterable<List<String>> _headUnits(List<String> head) sync* {
  // An `@` line inside a `/* */` is part of a note: measured as an annotation,
  // an unclosed `(` in it gave a span of 0 and the loop never moved on.
  final mask = _CommentMask();
  final opensAnnotation = <bool>[];
  for (final line in head) {
    opensAnnotation.add(!mask.inComment && line.trimLeft().startsWith('@'));
    mask.mask(line);
  }
  bool isNote(int i) => !opensAnnotation[i] && !_isIgnorePragma(head[i]);
  var start = 0;
  for (var i = 0; i < head.length;) {
    final pragma = _isIgnorePragma(head[i]);
    final note = isNote(i);
    // The parse measured every annotation to an end; 1 is a guard all the same.
    i +=
        opensAnnotation[i] ? _annotationSpan(head, i).clamp(1, head.length) : 1;
    if (pragma) continue;
    while (note && i < head.length && isNote(i)) {
      i++;
    }
    yield head.sublist(start, i);
    start = i;
  }
}

/// A one-line string literal, quotes included, and the `r` of a raw one, in
/// which a backslash escapes nothing. Left behind, that `r` read as a name, and
/// `import r'a.dart';` as a directive that never ends (#202).
final _stringLiteral = RegExp(r"""(?<![\w$])r(?:'[^']*'|"[^"]*")|"""
    r"""'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"""
    '"');

/// Whether [line] opens any directive kind, `part of` and `library` included.
///
/// The keyword may end the line — `import` with its URI on the next line is
/// legal Dart — so it is matched up to whitespace or end of line, not up to a
/// trailing space.
bool _startsDirectiveKeyword(String line) =>
    _anyDirective.hasMatch(_leadingCode(line));

/// Matched against a raw line, it says the keyword sits at column 0.
final _anyDirective =
    RegExp(r'''^(?:import|export|part|library)(?=[\s'"]|$)''');

/// [line] with its comments masked out and its indentation dropped: where a
/// directive keyword is looked for. `dart format` writes every directive at
/// column 0, but one indented with spaces or a tab, or behind a comment
/// (`/* legacy */ import …`), is a directive all the same (#148).
String _leadingCode(String line) => _CommentMask().mask(line).trimLeft();

/// Whether a line, read through [_leadingCode], opens an `import`, `export` or
/// `part` directive — the kinds that name another file, plus `part of`, which
/// [_partOf] tells apart once the whole directive is read.
final _fileDirective = RegExp(r'''^(?:import|export|part)(?=[\s'"]|$)''');

/// A `part of` directive, whatever whitespace separates its two words.
final _partOf = RegExp(r'^\s*part\s+of\b');

/// What a line above a file's last directive may begin with: a directive,
/// `library` or an annotation. `augment` too, which only reads on further.
final _header = RegExp(r'^(?:@|(?:import|export|part|library|augment)\b)');

/// Whether the directive [body] is a `part of`, with its comments masked out
/// so `part /* owner */ of` reads as one.
bool _isPartOf(List<String> body) {
  final mask = _CommentMask();
  return _partOf.hasMatch(body.map(mask.mask).join('\n'));
}

/// Every URI a directive [body] names, in source order.
///
/// That is the default one plus each `if (dart.library.x) 'uri'` target of a
/// conditional import or export. `show`, `hide`, `as` and `deferred` take bare
/// identifiers, so every quoted string in a directive's *code* is a URI.
/// Comments are masked out first — a `// see 'other.dart'` or a
/// `/* was 'old.dart' */` is not an import, and read as one it became a graph
/// edge and a dependency in use.
List<String> _directiveTargets(List<String> body) {
  final mask = _CommentMask();
  return [
    for (final match in _uriRun.allMatches(body.map(mask.mask).join('\n')))
      _uriOf(match),
  ];
}

/// Masks the comments out of directive source, one line at a time: every
/// character inside a `//` comment or a `/* */` block becomes a space, so a
/// quoted path in a comment is not read as a URI — and since the length never
/// changes, an index into the result is an index into the line.
///
/// Block comments nest in Dart and may span lines, so the depth is carried
/// from one [mask] call to the next. String literals are tracked, so a `//`
/// or `/*` inside a quoted URI is not a comment.
class _CommentMask {
  var _depth = 0;

  /// Whether the last line masked ended inside a block comment.
  bool get inComment => _depth > 0;

  String mask(String line) {
    final out = StringBuffer();
    String? quote;
    var escaped = false;
    // In `r'\'` the backslash is a plain character and the quote closes (#214).
    var raw = false;
    var i = 0;
    bool at(String pair) =>
        i + 1 < line.length && line[i] == pair[0] && line[i + 1] == pair[1];

    while (i < line.length) {
      final char = line[i];
      if (_depth > 0) {
        if (at('*/') || at('/*')) {
          _depth += at('/*') ? 1 : -1;
          out.write('  ');
          i += 2;
        } else {
          out.write(' ');
          i++;
        }
        continue;
      }
      if (quote != null) {
        out.write(char);
        if (escaped) {
          escaped = false;
        } else if (char == r'\' && !raw) {
          escaped = true;
        } else if (char == quote) {
          quote = null;
        }
        i++;
        continue;
      }
      if (char == "'" || char == '"') {
        quote = char;
        raw = _isRawPrefix(line, i);
      } else if (at('//')) {
        out.write(' ' * (line.length - i));
        break;
      } else if (at('/*')) {
        _depth++;
        out.write('  ');
        i += 2;
        continue;
      }
      out.write(char);
      i++;
    }
    return out.toString();
  }
}

/// Sorts the way `directives_ordering` reads a file: `dart:` first, then
/// `package:`, then relative, alphabetical inside each.
void _sortFlatly(List<_Directive> directives) {
  directives.sort((a, b) {
    final bySection = _section(a.uri).compareTo(_section(b.uri));
    if (bySection != 0) return bySection;
    final byUri = a.uri.compareTo(b.uri);
    return byUri != 0 ? byUri : a.order.compareTo(b.order);
  });
}

/// Which of the lint's three sections [uri] belongs to. `package:flutter/` is
/// deliberately not special here — singling it out is exactly what makes the
/// grouped output violate the lint.
int _section(String uri) {
  if (uri.startsWith('dart:')) return 0;
  if (uri.startsWith('package:')) return 1;
  return 2;
}

/// The path from the directory holding [from] to [to], both written with `/`
/// and relative to `lib/`. Null when there is nothing left to point at.
///
/// `src/p2/bar.dart` importing `src/foo.dart` gets `../foo.dart`;
/// `src/foo.dart` importing `src/p1/foo.dart` gets `p1/foo.dart`.
String? _relativePath(String from, String to) {
  final fromDir = from.split('/')..removeLast();
  final toParts = to.split('/');

  var common = 0;
  while (common < fromDir.length &&
      common < toParts.length - 1 &&
      fromDir[common] == toParts[common]) {
    common++;
  }

  final parts = [
    ...List.filled(fromDir.length - common, '..'),
    ...toParts.sublist(common),
  ];
  return parts.isEmpty ? null : parts.join('/');
}

/// The path the relative [uri] written in [file] reaches when it climbs above
/// the project, kept with its leading `..` segments; null for any other URI.
///
/// `resolveUri` has no path for it, and the moved file kept such a URI as it
/// was, now pointing somewhere else: one to a sibling package, in a run inside
/// a package the way melos runs it (#146). Re-aiming it is only text.
String? _climbing(String file, String uri) {
  if (uri.startsWith('/') || _scheme.hasMatch(uri)) return null;
  final parts = <String>[];
  for (final segment in [...file.split('/')..removeLast(), ...uri.split('/')]) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..' && parts.isNotEmpty && parts.last != '..') {
      parts.removeLast();
    } else {
      parts.add(segment);
    }
  }
  return parts.firstOrNull == '..' ? parts.join('/') : null;
}

/// The path, relative to `lib/`, that the relative [uri] written in [from]
/// points at — or null when [uri] is not a relative path to a Dart file.
///
/// Dart resolves [uri] against the file's `package:` URI, where `..` stops at
/// the package: `../../b.dart` from `src/a.dart` is `b.dart` (#371).
///
/// A scheme (`dart:`, `package:`, `http:`) or a leading `/` means the URI is
/// not relative to [from] at all. Only `.dart` targets count: a conditional
/// import's `== 'true'` value is quoted too, and is not a path.
String? _resolveInLib(String from, String uri) {
  if (!uri.endsWith('.dart') || uri.startsWith('/') || _scheme.hasMatch(uri)) {
    return null;
  }

  final parts = from.split('/')..removeLast();
  for (final segment in uri.split('/')) {
    if (segment == '.' || segment.isEmpty) continue;
    if (segment == '..') {
      if (parts.isNotEmpty) parts.removeLast();
      continue;
    }
    parts.add(segment);
  }
  return parts.join('/');
}

final _scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:');

/// [directive] with each of its URIs passed through [rewrite], which returns
/// the replacement or null to keep the URI as written.
///
/// Every quoted URI in the directive's code is a candidate — the default one
/// and each conditional target, on whichever line it sits — and nothing in a
/// trailing comment is. The rest of each line is kept byte for byte, so a
/// prefix, a `show` clause or a comment survives the rewrite.
_Directive _rewriteUris(
  _Directive directive,
  String? Function(String uri) rewrite,
) {
  final lines = _rewriteLines(directive.lines, rewrite);
  if (lines == null) return directive;

  return _Directive(
    directive.leading,
    lines,
    rewrite(directive.uri) ?? directive.uri,
    directive.order,
  );
}

/// The [lines] of one directive with each URI in its code passed through
/// [rewrite], as [_rewriteUris] describes — or null when [rewrite] kept every
/// one as written. A URI written as adjacent strings is written back as one
/// string, on the line it began on, and a comment between them after it
/// (#336).
List<String>? _rewriteLines(
  List<String> lines,
  String? Function(String uri) rewrite,
) {
  // Comments are masked to spaces, never cut, so every index into the code
  // is an index into the source as well — and a path quoted in a
  // `/* was 'old.dart' */` is never rewritten.
  final mask = _CommentMask();
  final code = lines.map(mask.mask).join('\n');
  final source = lines.join('\n');
  final out = StringBuffer();
  var last = 0;
  for (final match in _uriRun.allMatches(code)) {
    final replacement = rewrite(_uriOf(match));
    if (replacement == null) continue;
    // The gaps between the strings that hold a comment go after the new one,
    // verbatim: a `//` keeps its line break, so the `;` stays out of it. The
    // `r` of a raw string is that string's own.
    final pieces = _uriPattern.allMatches(match[0]!).toList();
    final notes = [
      for (var i = 1; i < pieces.length; i++)
        source
            .substring(
                match.start + pieces[i - 1].end, match.start + pieces[i].start)
            .replaceFirst(RegExp(r'r$'), ''),
    ].where((gap) => gap.trim().isNotEmpty).join();
    // A `'` in the joined URI would close a single-quoted string.
    final quote = replacement.contains("'") ? '"' : code[match.start];
    out
      ..write(source.substring(last, match.start))
      ..write('$quote$replacement$quote$notes');
    last = match.end;
  }
  // Nothing rewritten: every match ends past 0.
  if (last == 0) return null;
  return '$out${source.substring(last)}'.split('\n');
}

/// Sorts by URI, falling back to the original position so equal URIs keep
/// their relative order — [List.sort] is not stable.
void _sortByUri(List<_Directive> directives) {
  directives.sort((a, b) {
    final byUri = a.uri.compareTo(b.uri);
    return byUri != 0 ? byUri : a.order.compareTo(b.order);
  });
}

/// Whether [uri] points at a test double — a file whose name starts with one
/// of [prefixes] (e.g. `fake_client_repository.dart`).
///
/// Only ever called for project imports, so third-party packages whose name
/// happens to start with a prefix (`package:fake_async/fake_async.dart`,
/// `package:mock_web_server/mock_web_server.dart`) stay in the package group.
bool _isTestDouble(String uri, List<String> prefixes) {
  final fileName = uri.substring(uri.lastIndexOf('/') + 1);
  for (final prefix in prefixes) {
    if (fileName.startsWith(prefix)) return true;
  }
  return false;
}

/// The grouping key for [uri] under `--group-by-folder` (issue
/// import_sorter#69).
///
/// At [depth] 0 the whole directory is the key:
/// `package:app/a/b/foo.dart` -> `package:app/a/b`.
///
/// A [depth] above 0 counts segments *after* the package root, so depth 1 on
/// that URI yields `package:app/a`. Without the offset every project import
/// would share the single `package:app` key and grouping would do nothing.
String _folderKey(String uri, int depth) {
  final slash = uri.lastIndexOf('/');
  final dir = slash < 0 ? '' : uri.substring(0, slash);
  if (depth <= 0 || dir.isEmpty) return dir;
  final parts = dir.split('/');
  // `package:app/...` and root-absolute `/features/...` both spend their first
  // segment on the root itself, which is not a folder anyone groups by.
  final root =
      parts.first.startsWith('package:') || parts.first.isEmpty ? 1 : 0;
  return parts.take(root + depth).join('/');
}

/// Returns the first custom tier whose pattern matches [code], or null.
CustomTier? _matchTier(String code, List<CustomTier> tiers) {
  for (final tier in tiers) {
    if (code.contains(tier.pattern)) return tier;
  }
  return null;
}

/// Tracks, line by line, whether the source has left executable code.
///
/// A line is only a directive — or a group header of ours — when it *begins*
/// in code. Anything inside a string literal or a `/* */` block is text, and
/// hoisting it out of there rewrites what the file means: a commented-out
/// import used to come back to life, and a group comment inside a string used
/// to be stripped.
///
/// Strings nest: a `${…}` in a string that is not raw is code again, and a
/// string can open inside it. A generator's template holds exactly that, and
/// reading the inner `'''` as the outer one's end pulled the `import` lines of
/// the template out of the string (#161).
class _SourceScanner {
  /// What the source is inside of, innermost last: a string, or the code of
  /// an interpolation in one.
  final _stack = <_Nesting>[];

  /// Nesting depth of `/* … */`. Dart block comments nest, so a plain
  /// "look for the next `*/`" closes one level too early.
  int _commentDepth = 0;

  /// The `{`, `(` and `[` open in code outside every string.
  int _depth = 0;

  /// Whether the next line to be consumed begins in executable code.
  bool get startsInCode => _stack.isEmpty && _commentDepth == 0;

  /// Whether the top-level code so far ends on a `;` or a `}`, or there is
  /// none yet.
  var _ended = true;

  /// Whether the next line begins outside every string, body, argument list
  /// and literal: where a top-level declaration can start, in code or in a
  /// `/* */` that closes on it (#201).
  bool get startsAtTopLevel => _stack.isEmpty && _depth == 0;

  /// Whether the next line begins at the top level after a finished
  /// declaration, not in the rest of one: `void run() =>` then `    main();`.
  bool get startsDeclaration => startsAtTopLevel && _ended;

  /// Where the code of [line], the next to be consumed, begins: 0 when the
  /// line begins in code; when it begins in a `/* */` that closes on it, the
  /// first character after the comment with code in it (#197). Null when it
  /// begins in a string, or holds no code.
  int? codeStart(String line) {
    if (startsInCode) return 0;
    if (_stack.isNotEmpty) return null;
    final code = (_CommentMask().._depth = _commentDepth).mask(line);
    final at = code.length - code.trimLeft().length;
    return at < line.length ? at : null;
  }

  /// Where the `/* */` that [line], the next to be consumed, begins in closes:
  /// the index past its `*/`. Null when the line begins in code or a string,
  /// or the comment runs on past it (#212).
  int? commentEnd(String line) {
    if (_stack.isNotEmpty || _commentDepth == 0) return null;
    var depth = _commentDepth;
    for (var i = 0; i + 1 < line.length; i++) {
      final pair = line.substring(i, i + 2);
      if (pair != '/*' && pair != '*/') continue;
      depth += pair == '/*' ? 1 : -1;
      if (depth == 0) return i + 2;
      i++;
    }
    return null;
  }

  /// Advances the state past [line]. [topLevel], when given, gets the line
  /// with all but its top-level code blanked to spaces: comments, strings,
  /// and what is inside a `{}`, `()` or `[]`, whose brackets stay. With
  /// [nested] that code stays too, and what a string interpolates.
  void consume(String line, [StringBuffer? topLevel, bool nested = false]) {
    var i = 0;
    // The end of what [topLevel] has of the line.
    var kept = 0;
    while (i < line.length) {
      if (_commentDepth > 0) {
        final close = line.indexOf('*/', i);
        final nested = line.indexOf('/*', i);
        if (nested >= 0 && (close < 0 || nested < close)) {
          _commentDepth++;
          i = nested + 2;
          continue;
        }
        if (close < 0) break; // The comment runs on into the next line.
        _commentDepth--;
        i = close + 2;
        continue;
      }

      final top = _stack.lastOrNull;
      final quote = top?.quote;
      if (top != null && quote != null) {
        // In a string: its end, an escape, or a `${` that opens code.
        if (line.startsWith(quote, i)) {
          _stack.removeLast();
          i += quote.length;
        } else if (!top.raw && line[i] == r'\') {
          i += 2;
        } else if (!top.raw && line.startsWith(r'${', i)) {
          _stack.add(_Nesting.code());
          i += 2;
        } else if (nested && !top.raw && line[i] == r'$') {
          final name = _interpolated.matchAsPrefix(line, i + 1)?[0] ?? '';
          topLevel
            ?..write(' ' * (i + 1 - kept))
            ..write(name);
          i += 1 + name.length;
          kept = i;
        } else {
          i++;
        }
        continue;
      }

      final char = line[i];
      if (char == '/' && i + 1 < line.length) {
        final next = line[i + 1];
        if (next == '/') break; // Rest of the line is a comment.
        if (next == '*') {
          _commentDepth++;
          i += 2;
          continue;
        }
      }

      if (char == "'" || char == '"') {
        final opens = line.startsWith(char * 3, i) ? char * 3 : char;
        _stack.add(_Nesting.string(opens, raw: _isRawPrefix(line, i)));
        i += opens.length;
        continue;
      }

      // The code of an interpolation ends at the `}` that matches its `${`.
      if (top != null && char == '{') top.braces++;
      if (top != null && char == '}' && top.braces-- == 0) _stack.removeLast();
      final outside = top == null && _depth == 0;
      // A stray closer in a file that does not compile is not let go below 0.
      if (top == null && '{(['.contains(char)) _depth++;
      if (top == null && '})]'.contains(char) && _depth > 0) _depth--;
      if (top == null && _depth == 0 && char.trim().isNotEmpty) {
        _ended = char == ';' || char == '}';
      }
      // A bracket that opens from the top level or closes back to it is kept.
      if (topLevel != null &&
          (nested || outside || top == null && _depth == 0)) {
        topLevel
          ..write(' ' * (i - kept))
          ..write(char);
        kept = i + 1;
      }
      i++;
    }
    topLevel?.write(' ' * (line.length - kept));
    // A one-line string still open at the end of its line never closes. Only
    // malformed source does that, and it is read as closed.
    while (_stack.lastOrNull?.quote?.length == 1) {
      _stack.removeLast();
    }
  }
}

/// The name after the `$` of `'$name'`, which holds no `$` itself.
final _interpolated = RegExp(r'[A-Za-z_]\w*');

/// One level of [_SourceScanner]'s nesting: a string, by its [quote] (one
/// character or three) and whether it is [raw], or the code of a `${…}`,
/// with [braces] counting the `{` open inside it.
class _Nesting {
  _Nesting.string(String this.quote, {required this.raw});
  _Nesting.code()
      : quote = null,
        raw = false;

  final String? quote;
  final bool raw;
  var braces = 0;
}

/// Whether the quote at [quoteIndex] is preceded by the `r` of a raw string,
/// rather than by an identifier that merely ends in `r`.
bool _isRawPrefix(String line, int quoteIndex) {
  if (quoteIndex == 0 || line[quoteIndex - 1] != 'r') return false;
  if (quoteIndex == 1) return true;
  final before = line[quoteIndex - 2];
  return !RegExp(r'[A-Za-z0-9_$]').hasMatch(before);
}

/// One `import`/`export` directive, kept whole.
///
/// Sorting used to be line-based: a directive had to fit on a single line
/// ending in `;`. Anything else — a `show` clause wrapped by `dart format`, a
/// trailing `// comment`, a conditional `if (dart.library.…)` — failed that
/// test, fell through to the "not a directive" branch and was quietly dropped
/// out of the sorted block.
class _Directive {
  /// Lines glued directly above: `// ignore:` pragmas, annotations and, under
  /// `attachComments`, notes. They travel with the directive; leaving a
  /// pragma behind silently switches the suppression off.
  final List<String> leading;

  /// The directive's own source lines, trailing comment included.
  final List<String> lines;

  /// The quoted URI — the sort key, and what the group is decided from.
  /// Classifying by URI rather than by raw line text keeps a comment that
  /// mentions `dart:` from dragging a package import into the Dart group.
  final String uri;

  /// Original position, used only to break ties.
  final int order;

  const _Directive(this.leading, this.lines, this.uri, this.order);

  bool get isExport => _opensExport.hasMatch(_leadingCode(lines.first));

  /// The directive's source without trailing comments — what custom tier
  /// patterns are matched against.
  String get code {
    final mask = _CommentMask();
    return lines.map((line) => mask.mask(line).trimRight()).join(' ');
  }

  /// Where the `// ignore:` lines right above the directive start in
  /// [leading]. They suppress a lint on the directive's own line, so they
  /// never leave it; what comes before them may move (see `put`).
  int get pragmaStart {
    var cut = leading.length;
    while (cut > 0 && _isIgnorePragma(leading[cut - 1])) {
      cut--;
    }
    return cut;
  }

  /// Where the one-line `/* */` notes right above the directive start in
  /// [leading], with the `// ignore:` lines among them. With attach_comments
  /// off, such a note is the directive's only when nothing else parts the two,
  /// so what a dropped copy carries goes above them (#428).
  int get blockNoteStart {
    var cut = leading.length;
    while (cut > 0 &&
        (_isIgnorePragma(leading[cut - 1]) || _isBlockNote(leading[cut - 1]))) {
      cut--;
    }
    return cut;
  }

  /// Identity for duplicate detection: the directive and the `// ignore:`
  /// lines right above it, with runs of whitespace collapsed.
  ///
  /// Collapsing whitespace makes a directive `dart format` wrapped over two
  /// lines match the same one written on a single line. Trailing comments and
  /// pragmas are deliberately *kept*: two imports of the same library whose
  /// comments differ are not folded together, because dropping one would drop
  /// what it says. Deciding that a differently-written import is redundant
  /// needs a resolved element model — that is `dart fix`'s job, not this one's.
  ///
  /// Annotations and notes above are left out: a headerless block writes the
  /// first directive's on top as the file header, so counting them kept two
  /// copies on one run and folded them on the next (#66). The sorter moves a
  /// dropped copy's onto the kept one instead.
  String get signature {
    final own = [...leading.skip(pragmaStart), ...lines];
    return own.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// The groups one block of directives is split into.
class _Buckets {
  final dart = <_Directive>[];
  final flutter = <_Directive>[];
  final package = <_Directive>[];
  final projectPackageForm = <_Directive>[];
  final projectRelative = <_Directive>[];

  /// Test doubles (`fake_`/`mock_` files) split out of the project group when
  /// `testImports` is on. Mirrors the project group's package/relative split
  /// so both halves keep the same relative ordering.
  final testDoublePackageForm = <_Directive>[];
  final testDoubleRelative = <_Directive>[];

  /// One bucket per configured tier (issue import_sorter#81).
  final Map<CustomTier, List<_Directive>> tiers;

  _Buckets(List<CustomTier> customTiers)
      : tiers = {for (final tier in customTiers) tier: <_Directive>[]};

  bool get isEmpty =>
      dart.isEmpty &&
      flutter.isEmpty &&
      package.isEmpty &&
      projectPackageForm.isEmpty &&
      projectRelative.isEmpty &&
      testDoublePackageForm.isEmpty &&
      testDoubleRelative.isEmpty &&
      tiers.values.every((list) => list.isEmpty);
}

/// Result of a sort operation.
class ImportSortData {
  final String sortedFile;
  final bool updated;

  /// How many directives `removeDuplicates` dropped. Always 0 when the option
  /// is off, so a caller can report it without checking the flag.
  final int duplicatesRemoved;

  /// The 1-based line of a directive that never ends, a `;` or a quote
  /// missing, or null. The file is then [sortedFile] as it was, not [updated].
  final int? unterminatedAt;

  const ImportSortData(
    this.sortedFile,
    this.updated, {
    this.duplicatesRemoved = 0,
    this.unterminatedAt,
  });
}
