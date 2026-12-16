# ast-grep Rule Reference

Rules are declarative conditions an AST node must meet. They come in three
categories:

- **Atomic**: match a node by an intrinsic property, such as its code shape
  (`pattern`), its type (`kind`), or its text (`regex`).
- **Relational**: match by position relative to other nodes (`inside`, `has`,
  `precedes`, `follows`).
- **Composite**: combine other rules logically (`all`, `any`, `not`, `matches`).

## Rule file anatomy

```yaml
id: method-returning-bare-err # required, unique
language: go # required
severity:
  warning # hint | info | warning | error | off
  # `error` makes scan exit 1 on any match
message: bare err return in $NAME # metavariables interpolate
files: # glob allowlist, optional
  - "**/*.go"
ignores: # glob denylist, optional
  - "**/*_test.go"
utils: # named sub-rules, referenced by `matches`
  is-bare-return:
    pattern: return err
rule: # required, the matcher itself
  kind: method_declaration
  has:
    matches: is-bare-return
    stopBy: end
constraints: # extra conditions on captured metavariables
  NAME:
    regex: "^[A-Z]"
fix: | # optional, enables --update-all
  return fmt.Errorf("start: %w", err)
```

Every field of a rule object is optional, but at least one positive key
(`pattern`, `kind`, `all`, `any`, ...) must be present. A node matches a rule
object when it satisfies all fields in it, an implicit AND. When one field's
metavariable capture feeds another, wrap them in an explicit `all` to fix the
evaluation order.

## Property summary

| Property   | Type                   | Category   | Purpose                                    |
| ---------- | ---------------------- | ---------- | ------------------------------------------ |
| `pattern`  | string or object       | atomic     | match by code shape                        |
| `kind`     | string                 | atomic     | match by tree-sitter node kind             |
| `regex`    | string                 | atomic     | match the node's text (Rust regex)         |
| `nthChild` | number, string, object | atomic     | match by index among siblings              |
| `range`    | object                 | atomic     | match by line and column position          |
| `inside`   | object                 | relational | target sits inside a match of the sub-rule |
| `has`      | object                 | relational | target contains a match of the sub-rule    |
| `precedes` | object                 | relational | target appears before a match              |
| `follows`  | object                 | relational | target appears after a match               |
| `all`      | array                  | composite  | every sub-rule matches                     |
| `any`      | array                  | composite  | at least one sub-rule matches              |
| `not`      | object                 | composite  | the sub-rule does not match                |
| `matches`  | string                 | composite  | a named rule in `utils` matches            |

## Atomic rules

### pattern

String form uses ast-grep pattern syntax directly:

```yaml
pattern: fmt.Errorf($$$ARGS)
```

Object form handles patterns that are ambiguous or that will not parse
standalone:

- `context`: surrounding code that makes the snippet parse.
- `selector`: the kind inside that context you actually want to match.
- `strictness`: the matching algorithm, one of `cst`, `smart` (default), `ast`,
  `relaxed`, `signature`.

```yaml
pattern:
  context: "func f() { fmt.Println($A) }"
  selector: call_expression
```

Reach for the object form whenever a bare pattern returns nothing: check it with
`--debug-query=cst` and look for `ERROR` nodes in the tree.

### kind

Matches the tree-sitter node kind name, which is grammar-specific and does not
carry between languages. Go methods are `method_declaration` while plain
functions are `function_declaration`; TypeScript class methods are
`method_definition`. Derive the name rather than recalling it:

```shell
ast-grep run --lang "${LANG}" --pattern '<target snippet>' --debug-query=pattern
```

### regex

Matches the node's whole text against a Rust regex. It is not a positive rule on
its own, so it matches nodes of any kind whose text satisfies it. Pair it with a
`kind` or use it inside `constraints`.

### nthChild

Matches by 1-based index among the parent's children, counting named nodes only.

- number: exact position, `nthChild: 1`
- string: An+B formula, `nthChild: 2n+1`
- object: `position`, `reverse: true` to count from the end, and `ofRule` to
  filter the sibling list before counting

### range

Matches a node by character position. `start` and `end` each take 0-based `line`
and `column`; `start` is inclusive, `end` exclusive.

## Relational rules

```yaml
inside:
  kind: type_declaration
  stopBy: end
```

```yaml
has:
  pattern: return err
  stopBy: end
```

`precedes` and `follows` match sequential siblings. All four accept `stopBy`;
only `inside` and `has` accept `field`.

### stopBy

Controls where the relational search terminates.

- `neighbor` (default): stops as soon as the immediately adjacent node fails to
  match, so a deep match is missed.
- `end`: searches to the end of the direction, the root for `inside`, the leaves
  for `has`.
- a rule object: stops when a surrounding node matches that rule, inclusive.

Set `stopBy: end` unless you specifically want to stop at the first level.
Omitting it is the most common reason a relational rule finds nothing.

Under composition, `stopBy` belongs beside the operator it governs, as a sibling
of the `any` or `all` inside the relation, not on each branch:

```yaml
not:
  inside:
    any:
      - kind: function_declaration
      - kind: arrow_function
    stopBy: end
```

### field

Restricts the relation to a named field of the node, for example the `name` field
of a declaration or the `operator` field of a binary expression.

```yaml
has:
  field: name
  pattern: $NAME
```

## Composite rules

`all` matches when every sub-rule matches, and guarantees evaluation order, which
matters when a later rule reads a metavariable an earlier one captured:

```yaml
all:
  - kind: method_declaration
  - has:
      pattern: return err
      stopBy: end
```

`any` matches when at least one sub-rule matches:

```yaml
any:
  - pattern: console.log($$$ARGS)
  - pattern: console.warn($$$ARGS)
  - pattern: console.error($$$ARGS)
```

`not` matches when its single sub-rule does not:

```yaml
not:
  has:
    pattern: fmt.Errorf($$$ARGS)
    stopBy: end
```

`matches` references a rule defined in `utils` by id, which enables reuse and
recursive rules.

## Metavariables

### `$VAR`, single named node

Valid names use uppercase letters, digits, and underscores: `$META`,
`$META_VAR`, `$_`. Invalid: `$invalid`, `$123`, `$KEBAB-CASE`.

Reusing a name requires the captures to be equal, so `$A == $A` matches `a == a`
but not `a == b`.

### `$$VAR`, single unnamed node

Captures operators and punctuation, which named captures skip:

```yaml
rule:
  kind: binary_expression
  has:
    field: operator
    pattern: $$OP
```

### `$$$VAR`, zero or more nodes

Non-greedy multi-node capture, for argument and statement lists.
`fmt.Println($$$)` matches a call with no arguments, one, or several.
`func $NAME($$$ARGS) { $$$BODY }` matches whatever the parameter list holds.

### `$_VAR`, non-capturing

Names beginning with an underscore are not captured, so two occurrences may match
different content, and matching is cheaper. `$_F($_F)` matches both `test(a)` and
`testFunc(1 + 1)`.

### Detection limits

A metavariable is recognized only when its exact syntax appears and its text is
the entire content of one AST node. These do not work: `obj.on$EVENT`,
`"Hello $WORLD"`, `a $OP b` (use `$$OP`), `$jq` (lowercase).

## Worked examples

Methods containing a bare error return but no wrapping:

```yaml
rule:
  all:
    - kind: method_declaration
    - has:
        pattern: return err
        stopBy: end
    - not:
        has:
          pattern: fmt.Errorf($$$ARGS)
          stopBy: end
```

Logging inside a TypeScript class method:

```yaml
rule:
  pattern: console.log($$$ARGS)
  inside:
    kind: method_definition
    stopBy: end
```

Awaits not guarded by a try block:

```yaml
rule:
  all:
    - pattern: await $EXPR
    - not:
        inside:
          kind: try_statement
          stopBy: end
```

## Troubleshooting

| Symptom                           | Check                                                                                                                              |
| --------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| no matches at all                 | run `--debug-query=cst` on the pattern and look for `ERROR` nodes; if present, switch to the `context` plus `selector` object form |
| a `kind` matches nothing          | derive the kind for that language with `--debug-query=pattern`; kind names differ across grammars                                  |
| relational rule misses deep nodes | add `stopBy: end`                                                                                                                  |
| metavariable ignored              | make sure it is the whole text of one node, and uppercase                                                                          |
| rule too tangled to debug         | split it into `utils` entries and test each with `matches`                                                                         |
