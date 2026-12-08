# Tricky imports

A directive does not have to be one clean line to be sorted. There is nothing to
turn on here — every shape below is recognised, classified and sorted like any
other import, and each one has a test.

## What is sorted

**Imports `dart format` wrapped onto several lines**, usually because of a long
`show` or `as` clause — since Dart 3.7 the tall style puts every name on a line
of its own. They used to slide out of the sorted block and end up loose below
the groups. There is no bound on the line count, so a `show` list of 600 names
is read whole too:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Consumer, ProviderContainer;
```

**An `import` whose URI is on the next line.** Legal Dart, and sorted like any
other:

```dart
import
    'package:app/very/long/path/to/a/file.dart';
```

**Conditional imports.** Sorted by their first URI; every `if (dart.library.x)`
target is kept, rewritten by `--relative-imports`/`--package-imports`, and read
as an edge by `--report`:

```dart
import 'stub.dart'
    if (dart.library.io) 'io_impl.dart'
    if (dart.library.js_interop) 'web_impl.dart';
```

**A URI written as adjacent strings**, `import 'src/' 'b.dart';`, is one URI,
`src/b.dart`, as Dart reads it. It is sorted by it and read as an edge by
`--report`, and `--move`, `--relative-imports` and `--package-imports` write it
back as one string. A comment between the strings is kept, after the new one:
`import 'src/' /* legacy */ 'b.dart';` becomes
`import 'package:demo/src/b.dart' /* legacy */ ;`.

**A trailing comment** — line or block, even a block that runs on to the next
line. Sorted normally, with the comment kept where it was; a path quoted inside
it is never read as an import, never rewritten, and never becomes an edge in
the graph:

```dart
import 'package:app/x.dart'; // pinned until #412 lands
import 'package:app/y.dart'; /* was 'package:app/old_y.dart' */
```

**A double-quoted URI** holds whatever single quotes it likes:
`import "it's.dart";` is sorted as `it's.dart`.

**No space before the quote.** `import'dart:io';` is legal Dart. It is sorted
and read as an edge like `import 'dart:io';`, and kept as written.

**`// ignore:` above an import** travels with it. Sorting used to tear the
comment off and leave it below the block, silently switching the lint
suppression off. `// ignore_for_file:` applies to the whole file, so it stays
at the top. Both are read as the analyzer reads them: `//ignore:`,
`//  ignore:` and `/// ignore:` are `// ignore:` too, and
`//  ignore_for_file:` is `// ignore_for_file:`.

**A `/* */` between imports** stays whole, below the block like any other
comment there, even when a line in it reads like a doc comment or an
`// ignore_for_file:`. Those lines are its text, so they do not go on top.

**Classification by URI.** `import 'package:http/http.dart'; // uses dart:io`
used to be filed under **Dart imports** because of the word in the comment. The
URI decides, so it goes to **Package imports**.

**An indented directive, or one behind a block comment.** `dart format` never
leaves one, but an unformatted, generated or hand-edited file can. Since 3.0.0
it is read like any other: it is an edge for `--report`, `--move` rewrites it,
and the sort writes it back at column 0, as `dart format` would — the comment
on a line of its own right above it, which keeps it with its import through
`dart format` and the next sort. An annotation or an `// ignore:` above it goes
with it.
Before, it was invisible: `--report` called the file it imports dead, and
`--move` left it pointing at the old path.

```dart
  import 'package:http/http.dart';
/* legacy */ import 'dart:io';
```

is sorted to

```dart
// Dart imports:
/* legacy */
import 'dart:io';

// Package imports:
import 'package:http/http.dart';
```

A directive on the line where a `/* */` over several lines closes
(`*/ import 'dart:io';`) is read too, since 3.0.0. `--report` and `--move` see
it where it is, and `--move` keeps the `*/` in front of it. The sort puts the
directive on a line of its own, in its group. The comment, `*/` included,
stays where a comment between imports goes. An annotation or an `// ignore:`
on that line (`*/ @Deprecated('x')`) goes on a line of its own the same way
when a directive follows it, and stays with that directive.

## What is never moved

Text that only *looks* like a directive stays where it is. A commented-out
import stays commented out, and an import inside a string stays in the string:

```dart
/*
import 'package:app/disabled.dart';    // stays disabled
*/

const template = '''
import 'package:app/generated.dart';   // stays in the template
''';
```

The sorter tracks quotes, raw strings and `/* */` blocks — which nest in Dart —
line by line, and a string inside the `${…}` of another, as a code generator's
template writes it, so only a line that *begins* in executable code can be a
directive at all. Moving one out of a comment would bring dead code back to
life; moving one out of a string would change what the program prints.

A directive that never ends — its `;` or a closing quote missing — leaves the
whole file as it is, and the run fails with an error that names the file
and the line, as `dart format` does with a syntax error. The summary counts
such files on a line of their own, apart from files that could not be read or
written. Read on to the next `;`, the code
below it was sorted into the imports. The read stops at the first line no
directive can hold, a quote left open or a `{`. That is for a keyword at
column 0. An indented line that does not read as a whole directive is code,
not a broken one: `  part = 'x';` in a function body assigns a local named
`part`.

A directive ends at its own `;`. Code after it on the same line,
`import 'c.dart'; void main() => c();`, is not part of it: the sort moves
that code to a line of its own below the imports, and a second directive on
the line is sorted with the others.

The body of the file below the imports is never reordered: exactly one blank
line separates the directives from the first line of code, and every blank line
after that is yours.
