/// A Dart CLI tool that automatically organizes your import statements.
///
/// Sorts and groups imports in this order:
/// 1. Dart imports (`dart:`)
/// 2. Flutter imports (`package:flutter/`)
/// 3. Package imports (`package:`)
/// 4. Project imports (relative or `package:<your_package>/`)
///
/// Each group is sorted alphabetically.
///
/// ## Usage
///
/// ```
/// dart run tidy_imports
/// ```
///
/// See the [README](https://github.com/Franklyn-R-Silva/tidy_imports) for
/// full documentation and configuration options.
library;

export 'src/config.dart' show TidyConfig, CustomTier, ForbiddenImport;
export 'src/dependencies.dart' show DependencyAudit, auditDependencies;
export 'src/diff.dart' show unifiedDiff;
export 'src/doctor.dart'
    show DoctorFinding, FindingKind, LintState, diagnose, readLints;
export 'src/version.dart' show packageVersion, packageName;
export 'src/graph.dart'
    show Coupling, FeatureMetrics, ImportCut, ImportGraph, resolveUri;
export 'src/graph_export.dart'
    show reportJson, reportSarif, reportSchemaVersion, toDot, toMermaid;
export 'src/sort.dart'
    show
        ImportSortData,
        SortOptions,
        directiveUris,
        importUri,
        onlyExports,
        partUris,
        rewriteForMoves,
        sortImports;
export 'src/pubspec_sort.dart' show sortPubspec;
