# Editors, git hooks and melos

The same command everywhere: `dart run tidy_imports`, from the folder that holds
`pubspec.yaml`. Each snippet below hands it one file or a list of files.

A path given as an argument that names an existing file matches **that file
alone**, written with `/` or `\` (tidy_imports 2.8.0 and newer; before that,
every argument was a regular expression, so `lib/main.dart` also sorted
`packages/app/lib/main.dart`). Anything else is still a
[pattern](getting-started.md#choosing-which-files-to-sort).

Add `--exit-if-changed` to *check* instead of rewrite: nothing is written, and
the command exits 1 when a file needs sorting.

## VS Code

A task in `.vscode/tasks.json` sorts the file in the active editor:

```json
{
  "version": "2.0.0",
  "tasks": [
    {
      "label": "tidy_imports: this file",
      "type": "shell",
      "command": "dart run tidy_imports \"${relativeFile}\"",
      "presentation": { "reveal": "silent" },
      "problemMatcher": []
    },
    {
      "label": "tidy_imports: whole project",
      "type": "shell",
      "command": "dart run tidy_imports",
      "problemMatcher": []
    }
  ]
}
```

Run it with **Terminal → Run Task…**, or bind a key in `keybindings.json`
(**Preferences: Open Keyboard Shortcuts (JSON)**):

```json
{
  "key": "ctrl+alt+i",
  "command": "workbench.action.tasks.runTask",
  "args": "tidy_imports: this file"
}
```

`${relativeFile}` is relative to the workspace folder, so open the folder that
holds `pubspec.yaml`. Save the file first: VS Code reloads it from disk once
the task has rewritten it, unless it has unsaved changes.

## Android Studio and IntelliJ

**Settings → Tools → External Tools → +**:

| Field | Value |
|---|---|
| Name | `tidy_imports` |
| Program | `dart` |
| Arguments | `run tidy_imports "$FilePath$"` |
| Working directory | `$ProjectFileDir$` |

Then **Tools → External Tools → tidy_imports** sorts the current file, and
**Settings → Keymap → External Tools** gives it a shortcut. `$FilePath$` is the
absolute path of the file; `$ProjectFileDir$` has to be the folder that holds
`pubspec.yaml`.

## lefthook

[lefthook](https://lefthook.dev) runs git hooks from a `lefthook.yml` and needs
no Python. Sort the staged Dart files before each commit, and stage the result:

```yaml
# lefthook.yml
pre-commit:
  jobs:
    - name: tidy imports
      run: dart run tidy_imports {staged_files}
      glob: "*.dart"
      stage_fixed: true
```

Or refuse the commit instead, and leave the fixing to the author:

```yaml
pre-commit:
  jobs:
    - name: imports sorted
      run: dart run tidy_imports --exit-if-changed {staged_files}
      glob: "*.dart"
```

`glob` skips the job when no Dart file is staged. A file with build_runner's or
mockito's generated-code header is never sorted; output from a generator with a
header of its own belongs in [`ignored_files`](configuration.md#the-configuration-block),
or the hook and the generator rewrite the same files back and forth. A staged
file `ignored_files` lists is left alone. Tested with lefthook 2.2.4 on Linux.

The [pre-commit](https://pre-commit.com) framework's hook sorts the staged
files the same way; it is covered in [CI](ci.md#pre-commit).

## melos

In a [melos](https://melos.invertase.dev) workspace, run the tool **once from
the root**, not once per package: it walks `packages/` and every package the
root pubspec's [`workspace:`](getting-started.md#monorepos-and-pub-workspaces)
lists (and anything [`include_files`](configuration.md#the-configuration-block)
adds) and sorts each file as the package of the nearest `pubspec.yaml` above
it, with that package's [own config](configuration.md#in-a-monorepo) when it
has one. [`--sort-pubspec`](cleanup.md#sorting-pubspecyaml) sorts the pubspec of
each of those packages too. A run inside such a package and a run from the root
write the same thing.

```yaml
# pubspec.yaml at the workspace root (melos 7 and newer)
dev_dependencies:
  melos: ^8.0.0
  tidy_imports: ^2.8.0

tidy_imports:
  include_files:
    - ^/apps/

melos:
  scripts:
    tidy:
      run: dart run tidy_imports
      description: Sort the imports of every package in the workspace.
    tidy:check:
      run: dart run tidy_imports --exit-if-changed
      description: Fail if any import is unsorted (for CI).
```

`melos run tidy` sorts, `melos run tidy:check` fails CI on an unsorted file.
With melos 6 and older, the `scripts:` block goes in `melos.yaml` instead.
Tested with melos 8.10.1 and a pub workspace on Linux.
