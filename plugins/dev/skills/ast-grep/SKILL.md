---
name: ast-grep
description: >-
  Read code in stages with ast-grep: `outline` for a cheap structural map before
  reading a file or mapping a directory, `run` and `scan` for structural search
  that text search cannot express, and `fix` for structural rewrites. Use before
  opening an unfamiliar file, when locating a symbol or its members, when tracing
  imports or exports, when reviewing changed files, and when the query is about
  code shape (calls with given arguments, functions missing error handling,
  constructs nested in a particular context) rather than literal text.
---

# ast-grep

Read code in stages, cheapest rung first. Each rung earns the next.

| Rung       | Command                    | Answers                                      |
| ---------- | -------------------------- | -------------------------------------------- |
| 1. outline | `ast-grep outline`         | where is it, what is in this file or tree    |
| 2. run     | `ast-grep run --pattern`   | is this exact shape present                  |
| 3. scan    | `ast-grep scan --rule`     | which of these, judged by context or absence |
| 4. fix     | `fix:` plus `--update-all` | rewrite every one of them                    |

`ast-grep` and `sg` are the same binary.

## Gates

- Outline an unfamiliar file before reading it, then read only the line range the
  outline names. It costs one command and always pays.
- Stay on rung 2 while the query is a literal shape. Climb to rung 3 when the
  match depends on surrounding context (`inside`), on containing something
  (`has`), or on something being absent (`not`).
- Run the broader rung first even when you already know you need the narrower
  one. It is cheap, and it gives you the denominator to check the narrow result
  against: a rung-3 rule that drops something it should have kept looks
  identical to one that worked.
- A rule is **green** when it hits a snippet that should match and misses one
  that should not. Write both snippets before writing the rule.
- Read a `fix` as a diff first, then apply it.

Reach for `rg` instead when the target is comment text, string contents, config,
log output, or any other non-syntax text. ast-grep parses code; text search
searches text.

## Rung 1: outline

`outline` prints items (imports, functions, classes, structs, interfaces, enums)
and their direct members with line numbers. Defaults adapt to the input: a file
shows local structure with member digests, a directory shows only its exported
surface.

```shell
ast-grep outline "${FILE}"                            # table of contents
ast-grep outline "${DIR}" --items exports             # public surface of a subtree
ast-grep outline "${DIR}" --items imports             # who depends on what
ast-grep outline "${FILE}" --match "${SYMBOL}" --view expanded
ast-grep outline $(git diff --name-only HEAD) --items exports
```

Flags, views, and item kinds: [references/outline-reference.md](references/outline-reference.md).

`outline` reports local syntax only. It does not resolve references, infer types,
follow re-export chains, or build a call graph. Answer those with rungs 2 and 3
or a compiler-backed tool, then outline the files they surface.

## Rung 2: run

One pattern, one node kind, no context needed.

```shell
ast-grep run --lang go --pattern 'if err != nil { return err }' .
ast-grep run --lang typescript --pattern 'await $E' src/
ast-grep run --lang typescript --pattern 'fetch($$$ARGS)' --json src/
```

`$NAME` captures one node, `$$$NAME` captures a run of nodes, `$_NAME` matches
without capturing.

## Rung 3: scan

Author the rule as a file in the scratchpad and get it green against examples
before pointing it at the tree.

```shell
RULE="${SCRATCH}/rule.yml"

ast-grep scan --rule "${RULE}" "${SCRATCH}/yes.go"   # must hit
ast-grep scan --rule "${RULE}" "${SCRATCH}/no.go"    # must miss
ast-grep scan --rule "${RULE}" .                     # only now, the real tree
```

Most useful rules are composite. This one finds reads that execute at import
time, meaning the shape is present and no enclosing function contains it:

```yaml
id: module-level-settings-read
language: javascript
rule:
  all:
    - pattern: Meteor.settings
    - not:
        inside:
          any:
            - kind: function_declaration
            - kind: arrow_function
            - kind: function_expression
            - kind: method_definition
          stopBy: end
```

Two habits carry most rules:

- Put `stopBy: end` on every `inside` and `has` unless you specifically want to
  stop at the first level. Without it the search halts before reaching the node.
  Under composition it belongs beside the operator it governs: in the rule above
  it sits next to `any`, inside the `inside`, not on each branch of the `any`.
- Build up: `pattern` alone, then `kind`, then a relational rule, then compose
  with `all`, `any`, `not`.

Default output reads well and counts badly. For counting, diffing, or comparing
two runs, go through JSON:

```shell
ast-grep scan --rule "${RULE}" . --json=compact |
  jq -r '.[] | "\(.file):\(.range.start.line + 1)"' | sort -u
```

JSON line and column numbers are **0-indexed**, while the editor, git, and any
ticket you are reconciling against are 1-indexed. Add 1, as above, or be off by
one.

For a one-shot probe, `--inline-rules` skips the file. Single-quote the argument
so the shell leaves `$METAVAR` alone:

```shell
ast-grep scan --inline-rules 'id: probe
language: typescript
rule:
  pattern: console.log($$$ARGS)
  inside:
    kind: method_definition
    stopBy: end' src/
```

Full rule syntax, atomic through composite, and metavariable semantics:
[references/rule-reference.md](references/rule-reference.md).

## Rung 4: fix

Add `fix:` to a rule that is already green on the search. Metavariables captured
by the rule are substituted into the replacement.

```yaml
id: println-to-printf
language: go
rule:
  pattern:
    context: "func f() { fmt.Println($A) }"
    selector: call_expression
fix: fmt.Printf("%v\n", $A)
```

```shell
ast-grep scan --rule "${RULE}" .                  # prints the diff, changes nothing
ast-grep scan --rule "${RULE}" --update-all .     # writes it
```

Apply only against a diff you have read, over a tree whose changes you can
recover from with git.

Plenty of rewrites are too context-dependent to mechanize, and skipping rung 4 is
a normal outcome. The rule still earns its keep as a check.

## A rule is also a check

A green rule outlives the search that motivated it. Two uses, both invisible if
you treat rung 3 as only a way to find code.

**Audit an existing inventory.** A hand-written list of sites, in a ticket, a
comment, or a migration note, is a hypothesis about the tree. Run the rule and
diff the two. Sites in the list but not the result have moved or gone; sites in
the result but not the list are the interesting ones, and they are usually a
shape the list's author was not enumerating. A text search reproduces the
author's blind spot, because it is written from the same mental template; a
structural rule does not.

**Assert after editing.** Keep the rule and re-run it once the edits land. That
converts "I changed the sites I meant to" into a checkable claim. Expect a
specific residue rather than zero, and account for every survivor by name:
four files still matching, each traceable to a known out-of-scope reason, is a
verified state, while an unexplained survivor is unfinished work.

Set `severity: error` when the rule encodes an invariant, and `scan` exits 1 on
any match and 0 on none, so it works in a hook or CI:

```shell
ast-grep scan --rule "${RULE}" . --json=compact | jq 'length'   # count
ast-grep scan --rule "${RULE}" . >/dev/null; echo "$?"          # 1 if any match
```

Record the before count and the after count. A definition of done stated over
the real population is verified; one stated over a hand-built table is believed.

## Zero results

ast-grep reports a wrong query and an absent construct the same way: silence. A
zero-result run is a claim to verify, not an answer, and never the basis for
writing "there are none" anywhere. Three causes account for nearly all of it.

**The kind is wrong.** Kind names come from each language's tree-sitter grammar
and do not carry across languages. Go methods are `method_declaration`, not
`function_declaration`, so a rule written from JavaScript habits matches nothing
in Go and says nothing about why. Derive the kind from the code itself:

```shell
ast-grep run --lang go --pattern 'func (s *Server) Start() error { return nil }' \
  --debug-query=pattern
```

`--debug-query` dumps the tree of the **pattern**, not of the file, so paste the
target snippet in as the pattern to see how that language parses it. Use
`pattern` for how ast-grep reads the query, `ast` for named nodes, `cst` for
every node including punctuation.

**The pattern does not parse standalone.** A snippet valid inside a function can
be invalid at file scope, and the pattern then parses to `ERROR` nodes and
matches nothing. `fmt.Println($A)` is the case in Go: as a bare pattern it parses
as a type conversion and silently finds nothing. Give it the context it needs and
select the node you meant:

```yaml
rule:
  pattern:
    context: "func f() { fmt.Println($A) }"
    selector: call_expression
```

**The relation stopped short.** A relational rule without `stopBy: end` halts at
the immediate neighbor, so any intermediate node hides everything below it. An
`if` whose body is a `statement_block` is the common case in every C-family
language:

```yaml
inside: {kind: if_statement}                  # 0 hits: blocked by statement_block
inside: {kind: if_statement, stopBy: end}     # matches
```

Naming the intermediate kind also appears to fix this, and it is the wrong fix:
it pins the rule to one nesting shape and drops the same construct written with
a single unbraced statement. Add `stopBy: end` instead.

Check any surprising zero by running `--debug-query=cst` on the pattern and
looking for `ERROR` in the tree, then re-reading every relation for `stopBy`.
