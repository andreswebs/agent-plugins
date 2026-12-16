# ast-grep outline Reference

`ast-grep outline [OPTIONS] [PATHS]...` prints a compact structural map of source
code with line numbers: top-level items and their direct members. Local and
syntax-only, cheap enough to run before any full file read.

## Items and members

**Items** are top-level declarations: imports, functions, classes, structs,
interfaces, modules, enums.

**Members** are their direct children: fields, methods, constructors, enum
variants.

Member types (`method`, `field`) never match top-level items, and item filters
never match members. `--match` filters items only.

## Flags

### `--items <KIND>`

Selects which top-level items appear.

| Value       | Shows                            | Default for |
| ----------- | -------------------------------- | ----------- |
| `structure` | local declarations               | a file      |
| `exports`   | the public API surface           | a directory |
| `imports`   | dependencies                     |             |
| `all`       | import and export edges together |             |

### `--view <VIEW>`

Controls detail, listed from least to most.

| Value        | Prints                                   |
| ------------ | ---------------------------------------- |
| `names`      | bare names, for directory scans          |
| `signatures` | one line per item                        |
| `digest`     | signatures plus member names             |
| `expanded`   | one line per member with its line number |

### `--match <REGEX>`

Filters top-level items by name or signature. Rust regex syntax,
case-sensitive. Never matches members.

### `--type <TYPE[,TYPE...]>`

Keeps only some top-level symbol types, for example `--type class,function` or
`--type struct,enum`.

### `--pub-members`

Hides private members in views that print members.

### `--lang <LANG>`

For paths, restricts parsing to files of that language. Required for stdin,
since there is no file path to infer from.

### `--json[=<STYLE>]`

Emits structured entries with precise ranges. `--json=stream` gives one JSON
object per file. The flag needs `=` to take a value. Use it to pipe or
post-process; prefer text output for navigation.

## Recipes

Understand a file before editing it:

```shell
ast-grep outline "${FILE}"
ast-grep outline "${FILE}" --items imports
ast-grep outline "${FILE}" --items exports
```

Map an unfamiliar directory, then narrow by symbol type:

```shell
ast-grep outline "${DIR}" --items exports
ast-grep outline "${DIR}" --type struct,enum,function
```

Zoom into one symbol found by search, listing members with line numbers instead
of reading the body:

```shell
ast-grep outline "${FILE}" --match "${SYMBOL}" --type class --view expanded
```

Trace dependency direction to decide where a change belongs:

```shell
ast-grep outline "${DIR}" --items imports --view signatures
```

Summarize the structure and public surface of what you just changed:

```shell
ast-grep outline $(git diff --name-only HEAD) --items exports
```

## Limits

`outline` shows local syntax structure. It does not resolve references, infer
types, follow re-export chains, or build a call graph. Use `ast-grep run`,
`ast-grep scan`, `rg`, or a compiler-backed tool for those questions, then
outline the candidate files they surface.
