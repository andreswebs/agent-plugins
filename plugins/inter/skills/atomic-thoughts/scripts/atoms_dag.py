# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Structural checks, execution order and rendering for .atoms.json plans.

Commands:
  check PLAN               validate structure (and referenced sub-plans); exit 1 on errors
  waves PLAN [--state S]   print execution waves (frontier by frontier)
  mermaid PLAN             print a mermaid graph TD of the DAG
  markdown PLAN            render the markdown plan from the JSON
  contract PLAN --state S  fold resolved atoms into givens and emit the remaining graph
  record PLAN ID --status S --result R [--state F] [--force] [--date D]
         [--cite-file F --quote Q | --cite-ref R]
                           write one atom's status, result and citation into the state file
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import sys
import time
from collections import defaultdict
from collections.abc import Callable
from typing import Any, TypedDict, cast

Atom = dict[str, Any]
Plan = dict[str, Any]

KINDS: dict[str, str] = {
    "statement": "S",
    "norm": "N",
    "question": "Q",
    "action": "A",
    "decision": "D",
    "final": "F",
}
PLAN_KINDS = {"question", "action", "decision", "final"}
RESULT_REF = re.compile(r"<result_of_([A-Za-z0-9_-]+)>")
THEN = re.compile(r"\b(and then|then)\b", re.IGNORECASE)
PARENS = re.compile(r"\([^()]*\)")
NATURAL = re.compile(r"([A-Za-z]*)(\d*)")
PROTECTED = re.compile(r"`[^`]*`|\$[^$]+\$|<https?://[^\s<>]+>|https?://[^\s<>()\[\]]+")
ESCAPABLE = re.compile(r"[*_<\\]")
URL_TAIL = ".,;:!?"
ENTITY = re.compile(r"[#&]\w+;")
STATEMENT_SOURCES = {"situation", "assumption"}
# A run is the stem of its graph's file names, and an id has to fit in
# <result_of_ID>, so neither may hold a space or a path separator.
RUN_SHAPE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")
ID_SHAPE = re.compile(r"[A-Za-z][A-Za-z0-9_-]*")


class Stats(TypedDict):
    atoms: int
    kinds: dict[str, int]
    depth: int
    width: int
    plan: bool


def load(path: str) -> Any:
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def as_str(value: Any, default: str = "") -> str:
    return value if isinstance(value, str) else default


def as_str_list(value: Any) -> list[str]:
    if not isinstance(value, list):
        return []
    return [x for x in cast("list[Any]", value) if isinstance(x, str)]


def as_list_any(value: Any) -> list[Any]:
    return cast("list[Any]", value) if isinstance(value, list) else []


def as_str_dict(value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        return {}
    return {str(k): v for k, v in cast("dict[Any, Any]", value).items()}


def is_date(value: Any) -> bool:
    if not isinstance(value, str):
        return False
    try:
        datetime.date.fromisoformat(value)
    except ValueError:
        return False
    return len(value) == 10


def today() -> str:
    return time.strftime("%Y-%m-%d", time.gmtime())


def check_identity(plan: Plan) -> tuple[list[str], list[str]]:
    """The fields that name a graph outside its file: run, recorded_at, retired."""
    errors: list[str] = []
    warns: list[str] = []
    run = plan.get("run")
    if run is None:
        warns.append(
            "top-level 'run' is missing; the graph has no identity outside this file"
        )
    elif not (isinstance(run, str) and RUN_SHAPE.fullmatch(run)):
        errors.append(f"top-level 'run' {run!r} must match {RUN_SHAPE.pattern}")
    recorded = plan.get("recorded_at")
    if recorded is None:
        warns.append("top-level 'recorded_at' is missing")
    elif not is_date(recorded):
        errors.append(f"top-level 'recorded_at' {recorded!r} is not a YYYY-MM-DD date")
    retired = plan.get("retired")
    if retired is not None and not (
        isinstance(retired, list)
        and all(isinstance(r, str) for r in cast("list[Any]", retired))
    ):
        errors.append("top-level 'retired' must be a list of atom ids")
    revision = plan.get("revision")
    if revision is None:
        warns.append("top-level 'revision' is missing")
    elif isinstance(revision, bool) or not isinstance(revision, int) or revision < 1:
        errors.append(f"top-level 'revision' {revision!r} must be an integer from 1")
    return errors, warns


def deps_of(a: Atom) -> list[str]:
    return as_str_list(a.get("dependsOn"))


def atoms_of(plan: Plan) -> list[Atom]:
    raw = plan.get("atoms")
    if not isinstance(raw, list):
        return []
    return [cast("Atom", x) for x in cast("list[Any]", raw) if isinstance(x, dict)]


def index(atoms: list[Atom]) -> dict[str, Atom]:
    return {as_str(a.get("id")): a for a in atoms if isinstance(a.get("id"), str)}


def natural(aid: str) -> tuple[str, int, str]:
    m = NATURAL.match(aid)
    if m is None:
        return (aid, 0, aid)
    return (m.group(1), int(m.group(2) or 0), aid)


def topo_layers(
    atoms: list[Atom], by_id: dict[str, Atom]
) -> tuple[list[list[str]], list[str]]:
    """Kahn's algorithm by layers. Returns (layers, ids that lie on a cycle)."""
    indeg: dict[str, int] = {i: 0 for i in by_id}
    children: defaultdict[str, list[str]] = defaultdict(list)
    for a in atoms:
        aid = as_str(a.get("id"))
        for d in deps_of(a):
            if d in by_id and aid in by_id:
                indeg[aid] += 1
                children[d].append(aid)
    frontier = [i for i in by_id if indeg[i] == 0]
    layers: list[list[str]] = []
    seen: set[str] = set()
    while frontier:
        layers.append(sorted(frontier, key=natural))
        seen.update(frontier)
        nxt: list[str] = []
        for i in frontier:
            for c in children[i]:
                indeg[c] -= 1
                if indeg[c] == 0:
                    nxt.append(c)
        frontier = nxt
    # Kahn leaves behind the cycles and everything downstream of them; peeling
    # sinks off that remainder until none is left isolates the cycles.
    unreached = {i for i in by_id if i not in seen}
    while True:
        sinks = {i for i in unreached if not any(c in unreached for c in children[i])}
        if not sinks:
            break
        unreached -= sinks
    return layers, sorted(unreached, key=natural)


def ancestors_of(target: str, by_id: dict[str, Atom]) -> set[str]:
    seen: set[str] = set()
    stack = [target]
    while stack:
        cur = stack.pop()
        for d in deps_of(by_id.get(cur, {})):
            if d not in seen:
                seen.add(d)
                stack.append(d)
    return seen


def descendants_of(start: str, by_id: dict[str, Atom]) -> set[str]:
    children: defaultdict[str, list[str]] = defaultdict(list)
    for aid, a in by_id.items():
        for d in deps_of(a):
            children[d].append(aid)
    seen: set[str] = set()
    stack = [start]
    while stack:
        cur = stack.pop()
        for c in children[cur]:
            if c not in seen:
                seen.add(c)
                stack.append(c)
    return seen


def looks_compound(text: str) -> bool:
    stripped = ENTITY.sub("", PARENS.sub("", text))
    return bool(THEN.search(stripped)) or ";" in stripped


def option_gaps(atoms: list[Atom], fin: str) -> list[str]:
    """Options no atom is gated on, and options under which the final is skipped."""
    warns: list[str] = []
    gated_labels: defaultdict[str, set[str]] = defaultdict(set)
    for a in atoms:
        for did, label in as_str_dict(a.get("when")).items():
            gated_labels[did].add(as_str(label))
    for a in atoms:
        if a.get("kind") != "decision":
            continue
        did = as_str(a.get("id"))
        for label in as_str_list(a.get("options")):
            if label not in gated_labels[did]:
                warns.append(f"{did}: option {label!r} has no gated dependent")
                continue
            probe: Plan = {"atoms": [{"id": did, "status": "done", "result": label}]}
            _, _, status, _ = compute_waves({"atoms": atoms}, probe)
            if status.get(fin) == "skipped":
                warns.append(f"{fin}: unreachable when {did} = {label!r}")
    return warns


def check_transitions(doc: Plan) -> list[str]:
    """Validate a contraction log's shape, in a plan or in a state file."""
    transitions = doc.get("transitions")
    if transitions is None:
        return []
    if not isinstance(transitions, list):
        return ["top-level 'transitions' must be a list"]
    errors: list[str] = []
    for n, raw in enumerate(cast("list[Any]", transitions)):
        if not isinstance(raw, dict):
            errors.append(f"transitions[{n}]: must be an object")
            continue
        entry = cast("dict[str, Any]", raw)
        for key in ("n", "reason", "folded", "retired"):
            if key not in entry:
                errors.append(f"transitions[{n}]: missing '{key}'")
        if entry.get("n") != n + 1:
            errors.append(
                f"transitions[{n}]: 'n' is {entry.get('n')!r}, expected {n + 1}"
            )
        if entry.get("reason") not in ("explicit", "blocked"):
            errors.append(
                f"transitions[{n}]: reason {entry.get('reason')!r} is not explicit or blocked"
            )
        if not isinstance(entry.get("folded"), dict):
            errors.append(f"transitions[{n}]: 'folded' must be an object")
    return errors


def check(
    plan: Any, base_dir: str = ".", depth: int = 0
) -> tuple[list[str], list[str], Stats | None]:
    errors: list[str] = []
    warns: list[str] = []
    if not isinstance(plan, dict):
        return ["top level is not an object"], warns, None
    plan = cast("Plan", plan)
    for key in ("source", "contribution"):
        if not plan.get(key):
            warns.append(f"top-level '{key}' is missing or empty")
    context = plan.get("context")
    if context is not None and not (
        isinstance(context, list)
        and all(isinstance(c, str) for c in cast("list[Any]", context))
    ):
        errors.append("top-level 'context' must be a list of strings")
    errors += check_transitions(plan)
    id_errors, id_warns = check_identity(plan)
    errors += id_errors
    warns += id_warns
    retired = set(as_str_list(plan.get("retired")))
    groups_raw = plan.get("groups")
    groups_map: dict[str, Any] | None = None
    if groups_raw is not None:
        if isinstance(groups_raw, dict):
            groups_map = as_str_dict(groups_raw)
        else:
            errors.append(
                "top-level 'groups' must be an object mapping group name to conclusion"
            )
    raw_atoms = plan.get("atoms")
    if not isinstance(raw_atoms, list) or not raw_atoms:
        return ["'atoms' is missing or empty"], warns, None
    for x in cast("list[Any]", raw_atoms):
        if not isinstance(x, dict):
            errors.append("atom is not an object")
    atoms = atoms_of(plan)

    ids = [as_str(a.get("id"), "<no id>") for a in atoms]
    for dup in {i for i in ids if ids.count(i) > 1}:
        errors.append(f"duplicate id {dup}")
    by_id = index(atoms)
    is_plan = any(a.get("kind") in PLAN_KINDS for a in atoms)

    for a in atoms:
        aid = as_str(a.get("id"), "<no id>")
        for field in ("id", "kind", "text", "dependsOn"):
            if field not in a:
                errors.append(f"{aid}: missing '{field}'")
        if "id" in a and not ID_SHAPE.fullmatch(aid):
            errors.append(f"{aid}: id must match {ID_SHAPE.pattern}")
        folded_from = a.get("contractedFrom")
        if folded_from is not None and (
            a.get("kind") != "statement"
            or not isinstance(folded_from, str)
            or folded_from not in retired
        ):
            errors.append(
                f"{aid}: 'contractedFrom' must be on a statement and name a retired id"
            )
        if aid in retired:
            errors.append(
                f"{aid}: id was retired by an earlier revision of this run; take a fresh one"
            )
        group = a.get("group")
        if group is None:
            warns.append(f"{aid}: missing 'group'")
        elif groups_map is not None and as_str(group) not in groups_map:
            warns.append(f"{aid}: group {group!r} has no conclusion in 'groups'")
        kind = as_str(a.get("kind"))
        if kind not in KINDS:
            errors.append(f"{aid}: unknown kind {a.get('kind')!r}")
        elif not aid.startswith(KINDS[kind]):
            warns.append(f"{aid}: id prefix does not match kind {kind} ({KINDS[kind]})")
        refs_raw = a.get("refs")
        if refs_raw is not None and not (
            isinstance(refs_raw, list)
            and all(
                isinstance(r, str) and r.strip() for r in cast("list[Any]", refs_raw)
            )
        ):
            errors.append(f"{aid}: 'refs' must be a list of non-empty strings")
        raw_deps = a.get("dependsOn", [])
        if not isinstance(raw_deps, list):
            errors.append(f"{aid}: 'dependsOn' is not a list")
        deps = deps_of(a)
        for d in deps:
            if d == aid:
                errors.append(f"{aid}: depends on itself")
            elif d not in by_id:
                errors.append(f"{aid}: dependsOn references unknown id {d}")
        if not is_plan:
            continue
        text = as_str(a.get("text"))
        inp = a.get("input")
        if inp is not None and kind != "action":
            warns.append(f"{aid}: 'input' on a {kind}; only actions take inputs")
        if kind == "statement" and not deps and not a.get("source"):
            warns.append(
                f"{aid}: statement with neither 'source' nor dependencies; "
                f"expected one of {sorted(STATEMENT_SOURCES)} or a citation"
            )
        refs = set(
            RESULT_REF.findall(json.dumps(inp) if inp is not None else "")
        ) | set(RESULT_REF.findall(text))
        for r in sorted(refs - set(deps)):
            errors.append(
                f"{aid}: references <result_of_{r}> but {r} is not in dependsOn"
            )
        sub = a.get("plan")
        if sub is not None:
            sub = as_str(sub)
            if kind != "action":
                errors.append(f"{aid}: only an action may delegate to a sub-plan")
            sub_path = os.path.join(base_dir, sub)
            if not os.path.isfile(sub_path):
                errors.append(
                    f"{aid}: sub-plan {sub} not found (relative to the plan file)"
                )
            elif depth > 8:
                errors.append(f"{aid}: sub-plan nesting deeper than 8")
            else:
                try:
                    sub_plan = load(sub_path)
                except (OSError, ValueError) as exc:
                    errors.append(f"{aid}: sub-plan {sub} unreadable: {exc}")
                else:
                    if (
                        isinstance(sub_plan, dict)
                        and plan.get("run") is not None
                        and cast("Plan", sub_plan).get("run") == plan.get("run")
                    ):
                        errors.append(
                            f"{aid}: sub-plan {sub} shares the run {plan.get('run')!r}; "
                            "a sub-plan names its own run"
                        )
                    se, sw, _ = check(sub_plan, os.path.dirname(sub_path), depth + 1)
                    errors += [f"{aid} -> {sub}: {e}" for e in se]
                    warns += [f"{aid} -> {sub}: {w}" for w in sw]
        if kind == "action":
            if not a.get("verify") and sub is None:
                warns.append(f"{aid}: action without 'verify'")
            if looks_compound(text):
                warns.append(
                    f"{aid}: action text looks compound (contains 'then' or ';')"
                )
        if kind == "decision" and not as_str_list(a.get("options")):
            errors.append(f"{aid}: decision without non-empty 'options'")
        when = a.get("when")
        if when is not None:
            if not isinstance(when, dict):
                errors.append(f"{aid}: 'when' is not an object")
            else:
                for did, label in as_str_dict(when).items():
                    dec = by_id.get(did)
                    if did not in deps:
                        errors.append(
                            f"{aid}: 'when' references {did} which is not in dependsOn"
                        )
                    elif dec is None or dec.get("kind") != "decision":
                        errors.append(
                            f"{aid}: 'when' references {did} which is not a decision"
                        )
                    elif label not in as_str_list(dec.get("options")):
                        errors.append(
                            f"{aid}: 'when' label {label!r} is not an option of {did}"
                        )

    layers, cyclic = topo_layers(atoms, by_id)
    if cyclic:
        errors.append(f"cycle among {sorted(cyclic)}")

    kind_counts: defaultdict[str, int] = defaultdict(int)
    for a in atoms:
        kind_counts[as_str(a.get("kind"), "?")] += 1
    stats: Stats = {
        "atoms": len(atoms),
        "kinds": dict(sorted(kind_counts.items())),
        "depth": len(layers),
        "width": max((len(layer) for layer in layers), default=0),
        "plan": is_plan,
    }

    if is_plan and not cyclic:
        finals = [as_str(a.get("id")) for a in atoms if a.get("kind") == "final"]
        if len(finals) != 1:
            errors.append(
                f"a plan needs exactly one final atom, found {len(finals)}: {finals}"
            )
        else:
            fin = finals[0]
            for a in atoms:
                if fin in deps_of(a):
                    errors.append(
                        f"{as_str(a.get('id'))} depends on the final atom {fin}; final must be the sink"
                    )
            reach = ancestors_of(fin, by_id) | {fin}
            for aid in by_id:
                if aid not in reach:
                    warns.append(
                        f"{aid}: dead atom, nothing on the path to {fin} uses it"
                    )
            if not errors:
                warns += option_gaps(atoms, fin)
    return errors, warns, stats


class Args(argparse.Namespace):
    plan: str
    state: str | None
    out: str | None
    reason: str | None
    date: str | None
    atom: str
    status: str
    result: str | None
    force: bool
    cite_file: str | None
    quote: str | None
    cite_ref: str | None
    fn: Callable[[Args], int]


def cmd_check(args: Args) -> int:
    plan = load(args.plan)
    errors, warns, stats = check(plan, os.path.dirname(os.path.abspath(args.plan)))
    for w in warns:
        print(f"WARN  {w}")
    for e in errors:
        print(f"ERROR {e}")
    if stats is not None:
        label = "plan" if stats["plan"] else "formulation set"
        print(
            f"{label}: {stats['atoms']} atoms {stats['kinds']}, depth {stats['depth']}, width {stats['width']}"
        )
    print("OK" if not errors else f"FAIL ({len(errors)} errors)")
    return 0 if not errors else 1


def compute_waves(
    plan: Plan, state: Plan | None = None
) -> tuple[list[list[str]], list[str], dict[str, str], set[str]]:
    atoms = atoms_of(plan)
    by_id = index(atoms)
    status: dict[str, str] = {}
    result: dict[str, Any] = {}
    if state is not None:
        for a in atoms_of(state):
            aid = as_str(a.get("id"))
            st = as_str(a.get("status"))
            if st:
                status[aid] = st
            if "result" in a:
                result[aid] = a["result"]
    for a in atoms:
        aid = as_str(a.get("id"))
        for did, label in as_str_dict(a.get("when")).items():
            if status.get(did) == "done" and result.get(did) != label:
                status.setdefault(aid, "skipped")
    # An atom whose every dependency was skipped has nothing to read: it is an
    # orphan of the unchosen branch. A join keeps at least one live dependency.
    layers, _ = topo_layers(atoms, by_id)
    for layer in layers:
        for aid in layer:
            deps = deps_of(by_id[aid])
            if (
                aid not in status
                and deps
                and all(status.get(d) == "skipped" for d in deps)
            ):
                status[aid] = "skipped"
    blocked: set[str] = set()
    for aid, st in status.items():
        if st == "failed":
            blocked |= descendants_of(aid, by_id)
    remaining = {i for i in by_id if i not in status and i not in blocked}
    waves: list[list[str]] = []
    stuck: list[str] = []
    while remaining:
        ready = sorted(
            (
                i
                for i in remaining
                if not any(d in remaining for d in deps_of(by_id[i]))
            ),
            key=natural,
        )
        if not ready:
            stuck = sorted(remaining, key=natural)
            break
        waves.append(ready)
        remaining -= set(ready)
    return waves, stuck, status, blocked


def next_statement_ids(atoms: list[Atom], count: int, retired: list[str]) -> list[str]:
    """Fresh S ids continuing the run's numbering, retired ids included."""
    used = {
        natural(i)[1]
        for i in [as_str(a.get("id")) for a in atoms] + retired
        if i.startswith("S")
    }
    start = max(used, default=0) + 1
    return [f"S{start + i}" for i in range(count)]


def contract_plan(
    plan: Plan, state: Plan, date: str
) -> tuple[Plan, dict[str, Any], list[str]]:
    """Fold every resolved atom into a given, and return the remaining graph.

    A solved atom is a known condition, so its result becomes a statement and
    the atom itself retires. Skipped branches and everything a failure blocked
    leave the graph, which is what makes the remainder a new, simpler question.
    """
    atoms = atoms_of(plan)
    _, _, status, blocked = compute_waves(plan, state)
    results: dict[str, Any] = {
        as_str(a.get("id")): a["result"] for a in atoms_of(state) if "result" in a
    }
    warns: list[str] = []

    done = [a for a in atoms if status.get(as_str(a.get("id"))) == "done"]
    unchosen = {aid for aid, st in status.items() if st == "skipped"}
    broken = {aid for aid, st in status.items() if st == "failed"} | blocked
    gone = unchosen | broken
    remaining = [
        a
        for a in atoms
        if as_str(a.get("id")) not in status and as_str(a.get("id")) not in blocked
    ]

    folded = [a for a in done if a.get("kind") in PLAN_KINDS]
    fresh = next_statement_ids(atoms, len(folded), as_str_list(plan.get("retired")))
    rename: dict[str, str] = {}
    new_atoms: list[Atom] = []
    for a in done:
        aid = as_str(a.get("id"))
        if a.get("kind") not in PLAN_KINDS:
            rename[aid] = aid
            new_atoms.append(dict(a))
            continue
        new_id = fresh[folded.index(a)]
        rename[aid] = new_id
        text = results.get(aid)
        if not isinstance(text, str) or not text.strip():
            warns.append(
                f"{aid}: done with no recorded result; folded as an empty given"
            )
            text = ""
        new_atoms.append(
            {
                "id": new_id,
                "kind": "statement",
                "text": text,
                "source": "contracted",
                "group": as_str(a.get("group")),
                "dependsOn": [],
                "note": f"contracted from {aid}",
                "contractedFrom": aid,
            }
        )

    for a in remaining:
        copy = dict(a)
        deps: list[str] = []
        for d in deps_of(a):
            if d in rename:
                deps.append(rename[d])
            elif d in gone:
                warns.append(
                    f"{as_str(a.get('id'))}: dependency {d} left the graph; edge dropped"
                )
            else:
                deps.append(d)
        copy["dependsOn"] = deps
        # A settled decision no longer gates anything: the branch is now history.
        when = {k: v for k, v in as_str_dict(a.get("when")).items() if k not in rename}
        if when:
            copy["when"] = when
        else:
            copy.pop("when", None)
        blob = json.dumps(copy)
        for old, new in rename.items():
            blob = blob.replace(f"<result_of_{old}>", f"<result_of_{new}>")
        new_atoms.append(cast("Atom", json.loads(blob)))

    carried = {as_str(a.get("contractedFrom")) for a in new_atoms}
    for a in done:
        aid = as_str(a.get("id"))
        if aid not in carried and rename.get(aid) != aid:
            warns.append(f"{aid}: resolved but its result is not carried into the fold")

    # A fact nothing downstream reads is spent: releasing it is what makes the
    # remainder strictly simpler. Releasing one something still reads would be a
    # dropped given, so that case is a finding, not a release.
    released: list[str] = []
    new_by_id = index(new_atoms)
    final = next(
        (as_str(a.get("id")) for a in new_atoms if a.get("kind") == "final"), ""
    )
    if final:
        needed = ancestors_of(final, new_by_id) | {final}
        released = sorted((i for i in new_by_id if i not in needed), key=natural)
        kept_blob = json.dumps([a for a in new_atoms if as_str(a.get("id")) in needed])
        for rid in released:
            if f"<result_of_{rid}>" in kept_blob:
                warns.append(
                    f"{rid}: released as spent but a surviving atom still reads its result"
                )
        new_atoms = [a for a in new_atoms if as_str(a.get("id")) in needed]

    contracted: Plan = {
        "source": as_str(plan.get("source")),
        "contribution": as_str(plan.get("contribution")),
    }
    if plan.get("run") is not None:
        contracted["run"] = plan["run"]
    contracted["recorded_at"] = date
    revision = plan.get("revision")
    previous = (
        revision if isinstance(revision, int) and not isinstance(revision, bool) else 1
    )
    contracted["revision"] = previous + 1
    # Every id that leaves the graph stays spent for the run, so a later
    # revision never gives an old id a new meaning.
    kept = {as_str(a.get("id")) for a in new_atoms}
    gone_ids = {as_str(a.get("id")) for a in atoms} - kept
    retired_ids = sorted(set(as_str_list(plan.get("retired"))) | gone_ids, key=natural)
    if retired_ids:
        contracted["retired"] = retired_ids
    contracted["atoms"] = new_atoms
    for key in ("context", "groups"):
        if plan.get(key) is not None:
            contracted[key] = plan[key]

    if len(new_atoms) >= len(atoms):
        warns.append(
            f"not strictly simpler: {len(atoms)} atoms in, {len(new_atoms)} out"
        )

    transition: dict[str, Any] = {
        "folded": {as_str(a.get("id")): rename[as_str(a.get("id"))] for a in folded},
        "retired": sorted((as_str(a.get("id")) for a in done), key=natural),
        "skipped": sorted(unchosen, key=natural),
        "blocked": sorted(broken, key=natural),
        "released": released,
        "remaining": sorted((as_str(a.get("id")) for a in remaining), key=natural),
        "atoms_before": len(atoms),
        "atoms_after": len(new_atoms),
    }
    return contracted, transition, warns


def cmd_contract(args: Args) -> int:
    plan = cast("Plan", load(args.plan))
    if not args.state:
        print("ERROR contract needs --state", file=sys.stderr)
        return 1
    state = cast("Plan", load(args.state))
    errors, _, _ = check(plan, os.path.dirname(os.path.abspath(args.plan)))
    if errors:
        for e in errors:
            print(f"ERROR {e}")
        return 1
    contracted, transition, warns = contract_plan(plan, state, args.date or today())
    # A skipped branch is ordinary execution; only a failure makes the fold a recovery.
    reason = as_str(getattr(args, "reason", "")) or (
        "blocked" if transition["blocked"] else "explicit"
    )
    transition["reason"] = reason
    log = as_list_any(state.get("transitions"))
    transition["n"] = len(log) + 1
    for w in warns:
        print(f"WARN  {w}")
    print(
        f"transition {transition['n']} ({reason}): "
        f"{transition['atoms_before']} atoms -> {transition['atoms_after']}, "
        f"folded {list(transition['folded'])}, "
        f"skipped {transition['skipped']}, blocked {transition['blocked']}"
    )
    out = as_str(getattr(args, "out", ""))
    if out:
        with open(out, "w", encoding="utf-8") as fh:
            json.dump(contracted, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
        state["transitions"] = [*log, transition]
        with open(args.state, "w", encoding="utf-8") as fh:
            json.dump(state, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
        print(f"wrote {out} and logged the transition in {args.state}")
    else:
        print(json.dumps(contracted, indent=2, ensure_ascii=False))
    return 0


def decision_warnings(plan: Plan, state: Plan) -> list[str]:
    """Done decisions whose recorded result is not one of their option labels."""
    by_id = index(atoms_of(plan))
    warns: list[str] = []
    for a in atoms_of(state):
        aid = as_str(a.get("id"))
        dec = by_id.get(aid)
        if dec is None or dec.get("kind") != "decision" or a.get("status") != "done":
            continue
        options = as_str_list(dec.get("options"))
        if a.get("result") not in options:
            warns.append(
                f"{aid}: result {a.get('result')!r} is not one of its options "
                f"{options}; every atom gated on {aid} is skipped"
            )
    return warns


def cmd_waves(args: Args) -> int:
    plan = cast("Plan", load(args.plan))
    state = cast("Plan", load(args.state)) if args.state else None
    waves, stuck, status, blocked = compute_waves(plan, state)
    by_id = index(atoms_of(plan))
    if state is not None:
        for e in check_transitions(state):
            print(f"ERROR {e}")
        for w in decision_warnings(plan, state):
            print(f"WARN  {w}")
    for n, wave in enumerate(waves, 1):
        print(f"wave {n}:")
        for i in wave:
            a = by_id[i]
            print(f"  {i} ({as_str(a.get('kind'))}): {as_str(a.get('text'))}")
    if stuck:
        print(f"stuck: {stuck} (cycle or dependency on a blocked atom)")
    if state is not None:
        print(f"done: {sorted(i for i, s in status.items() if s == 'done')}")
        print(f"skipped: {sorted(i for i, s in status.items() if s == 'skipped')}")
        print(f"failed: {sorted(i for i, s in status.items() if s == 'failed')}")
        print(f"blocked: {sorted(blocked)}")
    return 0


RESULT_PATH_SUFFIXES = (".md", ".json", ".txt", ".csv")
QUOTE_MIN, QUOTE_MAX = 8, 300
SPACE = re.compile(r"\s+")


def squash(text: str) -> str:
    return SPACE.sub(" ", text).strip()


def citation_of(args: Args) -> tuple[dict[str, str] | None, list[str]]:
    """The citation the flags describe, or the reasons it cannot be stored.

    A quote is compared after collapsing whitespace, so a passage that wraps
    differently in the file still counts as verbatim.
    """
    if args.cite_ref is not None:
        if args.cite_file is not None or args.quote is not None:
            return None, ["--cite-ref excludes --cite-file and --quote"]
        if not args.cite_ref.strip():
            return None, ["--cite-ref is empty"]
        return {"ref": args.cite_ref}, []
    if args.cite_file is None and args.quote is None:
        return None, []
    if args.cite_file is None or args.quote is None:
        return None, ["--cite-file and --quote go together"]
    quote = squash(args.quote)
    if not QUOTE_MIN <= len(quote) <= QUOTE_MAX:
        return None, [
            f"--quote is {len(quote)} characters; a citation quotes {QUOTE_MIN} to {QUOTE_MAX}"
        ]
    try:
        with open(args.cite_file, "rb") as fh:
            data = fh.read()
    except OSError as exc:
        return None, [f"--cite-file {args.cite_file}: {exc.strerror}"]
    if quote not in squash(data.decode("utf-8", errors="replace")):
        return None, [f"--quote does not occur in {args.cite_file}"]
    path = os.path.normpath(args.cite_file).replace(os.sep, "/")
    return {
        "file": path,
        "quote": quote,
        "sha256": hashlib.sha256(data).hexdigest(),
    }, []


STATUSES = ("done", "failed", "skipped")


def looks_like_path(result: str) -> bool:
    """A result that names a file rather than stating a fact.

    Long results are written to the run's results directory and referenced by
    path, so a path-shaped result that does not exist is a dropped result.
    """
    if " " in result:
        return False
    return os.sep in result or result.endswith(RESULT_PATH_SUFFIXES)


def default_state_path(plan_path: str) -> str:
    return f"{plan_path.removesuffix('.atoms.json')}.state.json"


def record_errors(plan: Plan, state: Plan, args: Args) -> list[str]:
    """Every reason the recording must not happen; empty means write it."""
    errors: list[str] = []
    by_id = index(atoms_of(plan))
    atom = by_id.get(args.atom)
    target = index(atoms_of(state)).get(args.atom)
    if atom is None or target is None:
        return [f"{args.atom}: not an atom of {args.plan}"]
    if args.status != "skipped" and args.result is None:
        errors.append(f"{args.atom}: status {args.status} needs --result")
    if args.status == "done" and atom.get("kind") == "decision":
        options = as_str_list(atom.get("options"))
        if args.result not in options:
            errors.append(
                f"{args.atom}: result {args.result!r} is not one of its options {options}; "
                "a decision records the bare label"
            )
    if args.result is not None and looks_like_path(args.result):
        state_dir = os.path.dirname(
            os.path.abspath(args.state or default_state_path(args.plan))
        )
        candidates = (args.result, os.path.join(state_dir, args.result))
        if not any(os.path.isfile(c) for c in candidates):
            errors.append(
                f"{args.atom}: result names a file that does not exist: {args.result}"
            )
    if target.get("status") == "done" and not args.force:
        errors.append(
            f"{args.atom}: already done; pass --force to overwrite its result"
        )
    _, cite_errors = citation_of(args)
    errors += [f"{args.atom}: {e}" for e in cite_errors]
    return errors


def cmd_record(args: Args) -> int:
    plan = cast("Plan", load(args.plan))
    state_path = args.state or default_state_path(args.plan)
    created = not os.path.exists(state_path)
    state = cast("Plan", json.loads(json.dumps(plan)) if created else load(state_path))
    if created:
        # givens are known before anything runs: their result is their own text
        for a in atoms_of(state):
            if a.get("kind") in ("statement", "norm"):
                a["status"] = "done"
                a["result"] = as_str(a.get("text"))
    errors = record_errors(plan, state, args)
    for e in errors:
        print(f"ERROR {e}")
    if errors:
        return 1
    target = index(atoms_of(state))[args.atom]
    target["status"] = args.status
    target["recorded_at"] = args.date or today()
    if args.result is not None:
        target["result"] = args.result
    else:
        target.pop("result", None)
    citation, _ = citation_of(args)
    if citation is not None:
        target["citation"] = citation
    else:
        target.pop("citation", None)
    with open(state_path, "w", encoding="utf-8") as fh:
        json.dump(state, fh, indent=2, ensure_ascii=False)
        fh.write("\n")
    if created:
        print(f"created {state_path}")
    print(f"{args.atom}: {args.status}")
    waves, _stuck, _status, _blocked = compute_waves(plan, state)
    if waves:
        print(f"next: {waves[0]}")
    else:
        print("next: nothing left to run")
    return 0


def mermaid_lines(plan: Plan) -> list[str]:
    shapes: dict[str, tuple[str, str]] = {
        "statement": ("[", "]"),
        "norm": ("[[", "]]"),
        "question": ("([", "])"),
        "action": ("[", "]"),
        "decision": ("{", "}"),
        "final": ("((", "))"),
    }
    atoms = atoms_of(plan)
    out = ["graph TD"]
    for a in atoms:
        aid = as_str(a.get("id"))
        lo, hi = shapes.get(as_str(a.get("kind")), ("[", "]"))
        label = as_str(a.get("text")).replace('"', "'")
        if len(label) > 60:
            label = label[:57] + "..."
        # Mermaid reads angle brackets in quoted labels as HTML; entity codes survive.
        label = label.replace("<", "#lt;").replace(">", "#gt;")
        out.append(f'  {aid}{lo}"{aid}: {label}"{hi}')
    for a in atoms:
        aid = as_str(a.get("id"))
        when = as_str_dict(a.get("when"))
        for d in deps_of(a):
            gate = as_str(when.get(d))
            edge = f"-->|{gate}|" if gate else "-->"
            out.append(f"  {d} {edge} {aid}")
    return out


def cmd_mermaid(args: Args) -> int:
    print("\n".join(mermaid_lines(cast("Plan", load(args.plan)))))
    return 0


def escape_md(text: str) -> str:
    """Escape emphasis and tag characters so text survives renderers and markdownlint --fix.

    Code spans, $math$ and URLs are left as they are; bare URLs become autolinks.
    """
    pieces: list[str] = []
    pos = 0
    for m in PROTECTED.finditer(text):
        pieces.append(ESCAPABLE.sub(r"\\\g<0>", text[pos : m.start()]))
        token = m.group(0)
        if token.startswith("http"):
            url = token.rstrip(URL_TAIL)
            pieces.append(f"<{url}>" + ESCAPABLE.sub(r"\\\g<0>", token[len(url) :]))
        else:
            pieces.append(token)
        pos = m.end()
    pieces.append(ESCAPABLE.sub(r"\\\g<0>", text[pos:]))
    return "".join(pieces)


def entry_line(a: Atom) -> str:
    parts = [as_str(a.get("kind"), "?")]
    source = escape_md(as_str(a.get("source")))
    if source:
        parts.append(source)
    deps = deps_of(a)
    if deps:
        parts.append("from " + " + ".join(deps))
    for did, label in as_str_dict(a.get("when")).items():
        parts.append(f"when {did} = {label}")
    line = f"**{as_str(a.get('id'))} ({', '.join(parts)})**: {escape_md(as_str(a.get('text')))}"
    options = as_str_list(a.get("options"))
    if options:
        line += f" _Options: {escape_md(', '.join(options))}._"
    refs = as_str_list(a.get("refs"))
    if refs:
        line += f" _Refs: {escape_md(', '.join(refs))}._"
    for key, label in (("plan", "Sub-plan"), ("verify", "Verify"), ("note", "Note")):
        value = escape_md(as_str(a.get(key)))
        if value:
            tail = "." if key == "plan" else ""
            line += f" _{label}: {value}{tail}_"
    return line


def executor_preamble(atoms: list[Atom]) -> list[str]:
    final = next(
        (as_str(a.get("id")) for a in atoms if as_str(a.get("kind")) == "final"), ""
    )
    done = (
        f"The plan is done when the final atom {final} is resolved"
        if final
        else ("The plan is done when the final atom is resolved")
    )
    return [
        "## How to work this plan",
        "",
        (
            "Work in the wave order listed at the bottom. Resolve every question and record its"
            " result as a self-contained sentence or value that a stranger could use without seeing"
            " how it was produced; when an answer comes from a source, the result names that source."
            " `<result_of_ID>` in an atom's text is a placeholder: replace it with the recorded"
            f" result of the atom it names. {done}; its result is the deliverable."
        ),
        "",
    ]


def cmd_markdown(args: Args) -> int:
    plan = cast("Plan", load(args.plan))
    atoms = atoms_of(plan)
    is_plan = any(a.get("kind") in PLAN_KINDS for a in atoms)
    groups_map = as_str_dict(plan.get("groups"))
    contribution = escape_md(as_str(plan.get("contribution")))
    out: list[str] = []
    if is_plan:
        out += [
            f"**{contribution}** _(answer-equivalent to the situation below)_",
            "",
            f"**Situation**: {escape_md(as_str(plan.get('source')))}",
            "",
        ]
    else:
        out += [f"**{contribution}** _(what THIS text argues, not what it cites)_", ""]
    if any(as_str(a.get("kind")) == "question" for a in atoms):
        out += executor_preamble(atoms)
    context = as_str_list(plan.get("context"))
    if context:
        out += ["## Context", ""]
        for c in context:
            out += [escape_md(c), ""]
    groups: list[str] = []
    for a in atoms:
        g = as_str(a.get("group"))
        if g not in groups:
            groups.append(g)
    for g in groups:
        out += [f"## {escape_md(g)}", ""]
        for a in atoms:
            if as_str(a.get("group")) == g:
                out += [entry_line(a), ""]
        conclusion = escape_md(as_str(groups_map.get(g)))
        if conclusion:
            label = "Phase conclusion" if is_plan else "Group conclusion"
            out += [f"_{label}: {conclusion}_", ""]
    out += ["## Graph", "", "```mermaid", *mermaid_lines(plan), "```", ""]
    if is_plan:
        waves, _, _, _ = compute_waves(plan)
        out += ["## Waves", ""]
        for n, wave in enumerate(waves, 1):
            out.append(f"{n}. {', '.join(wave)}")
    print("\n".join(out).rstrip() + "\n", end="")
    return 0


def main() -> None:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = ap.add_subparsers(dest="cmd", required=True)
    commands: list[tuple[str, Callable[[Args], int], bool]] = [
        ("check", cmd_check, False),
        ("waves", cmd_waves, True),
        ("mermaid", cmd_mermaid, False),
        ("markdown", cmd_markdown, False),
        ("contract", cmd_contract, True),
        ("record", cmd_record, True),
    ]
    for name, fn, has_state in commands:
        p = sub.add_parser(name)
        p.add_argument("plan")
        if has_state:
            p.add_argument(
                "--state", help="state file (default: <plan stem>.state.json)"
            )
        if name == "record":
            p.add_argument("atom", help="id of the atom to record")
            p.add_argument("--status", choices=STATUSES, required=True)
            p.add_argument(
                "--result",
                help="a self-contained sentence or value, or the path of a results file",
            )
            p.add_argument(
                "--force", action="store_true", help="overwrite an atom already done"
            )
            p.add_argument("--cite-file", help="the file the result came from")
            p.add_argument("--quote", help="a verbatim passage of --cite-file")
            p.add_argument("--cite-ref", help="a URL or command the result came from")
        if name in ("record", "contract"):
            p.add_argument(
                "--date",
                help="YYYY-MM-DD the belief was formed (default: today, UTC)",
            )
        if name == "contract":
            p.add_argument(
                "--out", help="write the contracted plan here and log the hop"
            )
            p.add_argument(
                "--reason",
                choices=["explicit", "blocked"],
                help="why the fold was triggered (default: blocked if anything left the graph)",
            )
        p.set_defaults(fn=fn)
    args = ap.parse_args(namespace=Args())
    sys.exit(args.fn(args))


if __name__ == "__main__":
    main()
