# /// script
# requires-python = ">=3.12"
# dependencies = ["pyyaml"]
# ///
"""The mechanical half of the skill-wiki skill.

The wiki is a directory of Markdown records with YAML front matter under
<root>/skill-wiki/, where <root> is AGENT_ARTIFACTS_DIR or, unset, the
working directory's .local/data/agentartifacts:

    sources/<id>.md     one manifest per knowledge artifact
    learnings/<id>.md   one learning, tied to its evidence
    skills/<name>.md    one record per skill the wiki tracks
    config.yaml         optional: producers and extra source kinds
    index.md            written by `index`, never by hand
    log.md              append-only history, written by the agent

config.yaml, when present:

    producers:              artifacts-root subdirectory -> how to register it
      <dir>:
        kind: <source kind>
        per-directory: true   one source per child directory, not per file
        strip: <suffix>       removed from a child directory's name for its id
    source-kinds: [...]     kinds added to the defaults

A subdirectory with no producer entry registers each file as `document`.

Commands (all exit 0 on success, 1 on a failure they report):

    register [--path P --kind K --id ID --origin O]...
        Draft a source manifest for every artifact under <root> that has
        none, taking kind from the config's producer entry for its
        subdirectory (else `document`) and origin from the subdirectory's
        name, and for each --path given explicitly. Prints the
        ids written.
    index [--mermaid ID]
        Validate every record and write index.md. With --mermaid, print
        the graph around one id instead.
    show ID
        Print one record and every record linked to it, both directions.
    brief [--skill S]... [--platform P]... [--all]
        Print each skill's state and evidence, then every learning that
        affects those skills or platforms (facts, pitfalls, methods,
        decisions, then open proposals). Absorbed learnings and learnings
        that only affect retired skills are left out unless --all.
    lint
        Report evidence-less learnings, dangling ids, missing paths,
        unregistered artifacts, slug collisions, `covers` patterns that
        match nothing, overrides and absorbed locators that name nothing,
        and open proposals against retired skills. Exit 1 when anything is
        reported. Gates are evidence, not rules: lint never compares a
        skill's state with them.

A `run` source may declare `covers`: glob patterns relative to <root>
(`**` crosses directories) naming the files the run produced. A file
matched by a pattern, or lying under a matched directory, counts as
registered, so a run's outputs need no manifest each.
"""

from __future__ import annotations

import argparse
import os
import re
import sys
import time
from pathlib import Path
from typing import Any, cast

import yaml

STATES = ("candidate", "draft", "verified", "released", "retired")
LEARNING_KINDS = ("fact", "pitfall", "method", "decision", "proposal")
PROPOSAL_STATUSES = ("open", "applied", "rejected")
ABSORBABLE = ("fact", "pitfall", "method")
DEFAULT_SOURCE_KINDS = (
    "guide",
    "report",
    "field-test",
    "audit",
    "review",
    "handoff",
    "plan",
    "run",
    "document",
)
STAMP = re.compile(r"\.(\d{8}T\d{6}Z)\.")
FRONT = re.compile(r"\A---\n(.*?)\n---\n?(.*)\Z", re.DOTALL)
SLUG = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")


def artifacts_root() -> Path:
    root = os.environ.get("AGENT_ARTIFACTS_DIR") or os.path.join(
        os.getcwd(), ".local", "data", "agentartifacts"
    )
    return Path(root)


def inside_artifacts(cwd: Path) -> bool:
    """Run from inside the artifacts root, the working-directory default nests a
    new wiki there and register writes paths that do not resolve from the
    project root."""
    env = os.environ.get("AGENT_ARTIFACTS_DIR")
    if env:
        return cwd.resolve().is_relative_to(Path(env).resolve())
    marker = (".local", "data", "agentartifacts")
    parts = cwd.resolve().parts
    return any(parts[i : i + 3] == marker for i in range(len(parts) - 2))


def today() -> str:
    return time.strftime("%Y-%m-%d", time.gmtime())


def slugify(text: str) -> str:
    text = re.sub(r"[^a-z0-9]+", "-", text.lower())
    return text.strip("-")


class Record:
    def __init__(self, kind: str, path: Path, meta: dict[str, Any], body: str):
        self.kind = kind  # source | learning | skill
        self.path = path
        self.meta = meta
        self.body = body

    @property
    def id(self) -> str:
        return str(self.meta.get("id") or self.meta.get("name") or self.path.stem)

    def links(self) -> list[tuple[str, str]]:
        """(relation, target id) pairs this record points at."""
        out: list[tuple[str, str]] = []
        for key in ("evidence", "derived-from", "absorbed"):
            for item in as_list(self.meta.get(key)):
                out.append((key, str(item).split("#", 1)[0]))
        for item in as_list(self.meta.get("affects")):
            out.append(("affects", str(item)))
        for gate in as_list(self.meta.get("gates")):
            g = as_dict(gate)
            if g and g.get("source"):
                out.append(("gates", str(g["source"])))
        if self.meta.get("override"):
            out.append(("override", str(self.meta["override"])))
        return out


def as_list(value: Any) -> list[Any]:
    if value is None:
        return []
    return cast("list[Any]", value) if isinstance(value, list) else [value]


def as_dict(value: Any) -> dict[str, Any] | None:
    return cast("dict[str, Any]", value) if isinstance(value, dict) else None


class Producer:
    def __init__(self, kind: str, per_directory: bool, strip: str):
        self.kind = kind
        self.per_directory = per_directory
        self.strip = strip


class Wiki:
    def __init__(self, root: Path):
        self.root = root
        self.dir = root / "skill-wiki"
        self.records: dict[str, Record] = {}
        self.problems: list[str] = []
        self.source_kinds: tuple[str, ...] = DEFAULT_SOURCE_KINDS
        self.producers: dict[str, Producer] = {}

    def load_config(self) -> None:
        path = self.dir / "config.yaml"
        if not path.is_file():
            return
        try:
            raw = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
        except yaml.YAMLError as exc:
            self.problems.append(f"{rel(path)}: bad YAML: {exc}")
            return
        cfg = as_dict(raw)
        if cfg is None:
            self.problems.append(f"{rel(path)}: not a mapping")
            return
        extra = [str(k) for k in as_list(cfg.get("source-kinds"))]
        self.source_kinds = DEFAULT_SOURCE_KINDS + tuple(
            k for k in extra if k not in DEFAULT_SOURCE_KINDS
        )
        for name, entry in (as_dict(cfg.get("producers")) or {}).items():
            e = as_dict(entry)
            kind = str(e.get("kind")) if e else ""
            if kind not in self.source_kinds:
                self.problems.append(
                    f"{rel(path)}: producer {name!r} kind {kind!r} not in {', '.join(self.source_kinds)}"
                )
                continue
            assert e is not None
            self.producers[str(name)] = Producer(
                kind, bool(e.get("per-directory")), str(e.get("strip") or "")
            )

    def load(self) -> None:
        self.load_config()
        for kind, sub in (
            ("source", "sources"),
            ("learning", "learnings"),
            ("skill", "skills"),
        ):
            for path in sorted((self.dir / sub).glob("*.md")):
                text = path.read_text(encoding="utf-8")
                m = FRONT.match(text)
                if not m:
                    self.problems.append(f"{rel(path)}: no front matter")
                    continue
                try:
                    meta: dict[str, Any] = yaml.safe_load(m.group(1)) or {}
                except yaml.YAMLError as exc:
                    self.problems.append(f"{rel(path)}: bad front matter: {exc}")
                    continue
                rec = Record(kind, path, meta, m.group(2))
                if rec.id != path.stem:
                    self.problems.append(
                        f"{rel(path)}: id {rec.id!r} differs from file name"
                    )
                if not SLUG.match(rec.id):
                    self.problems.append(f"{rel(path)}: id {rec.id!r} is not a slug")
                if rec.id in self.records:
                    self.problems.append(
                        f"{rel(path)}: id {rec.id!r} already used by {rel(self.records[rec.id].path)}"
                    )
                    continue
                self.records[rec.id] = rec

    def by_kind(self, kind: str) -> list[Record]:
        return sorted(
            (r for r in self.records.values() if r.kind == kind), key=lambda r: r.id
        )

    def check(self) -> list[str]:
        """Validate fields and links; returns the problems found."""
        out: list[str] = list(self.problems)
        registered = {self.source_key(r) for r in self.by_kind("source")}
        out += self.check_covers()
        for r in self.records.values():
            where = rel(r.path)
            for relation, target in r.links():
                if target not in self.records:
                    out.append(f"{where}: {relation} names unknown id {target!r}")
            if r.kind == "source":
                kind = r.meta.get("kind")
                if kind not in self.source_kinds:
                    out.append(
                        f"{where}: source kind {kind!r} not in {', '.join(self.source_kinds)}"
                    )
                p = r.meta.get("path")
                if not p:
                    out.append(f"{where}: source has no path")
                elif not Path(p).exists():
                    out.append(f"{where}: path {p} does not exist")
                if not r.meta.get("date"):
                    out.append(f"{where}: source has no date")
                if "to be filled" in r.body:
                    out.append(f"{where}: drafted manifest not filled in")
            elif r.kind == "learning":
                if r.meta.get("kind") not in LEARNING_KINDS:
                    out.append(
                        f"{where}: learning kind {r.meta.get('kind')!r} not in {', '.join(LEARNING_KINDS)}"
                    )
                evidence = as_list(r.meta.get("evidence"))
                if not evidence:
                    out.append(f"{where}: learning has no evidence")
                if r.meta.get("kind") == "proposal":
                    status = r.meta.get("status", "open")
                    if status not in PROPOSAL_STATUSES:
                        out.append(
                            f"{where}: proposal status {status!r} not in {', '.join(PROPOSAL_STATUSES)}"
                        )
                    if not as_list(r.meta.get("affects")):
                        out.append(f"{where}: proposal names no skill in affects")
                for item in evidence:
                    if "#" not in str(item):
                        out.append(
                            f"{where}: evidence {item!r} has no locator after '#'"
                        )
                if not r.meta.get("title"):
                    out.append(f"{where}: learning has no title")
                for target in as_list(r.meta.get("affects")):
                    t = self.records.get(str(target))
                    if t and t.kind != "skill":
                        out.append(
                            f"{where}: affects {target!r}, which is a {t.kind}, not a skill"
                        )
                    if (
                        t
                        and t.meta.get("state") == "retired"
                        and r.meta.get("kind") == "proposal"
                        and r.meta.get("status", "open") == "open"
                    ):
                        out.append(
                            f"{where}: open proposal against retired skill {target!r}"
                        )
                absorbed = r.meta.get("absorbed")
                if absorbed:
                    skill, _, locator = str(absorbed).partition("#")
                    t = self.records.get(skill)
                    if r.meta.get("kind") not in ABSORBABLE:
                        out.append(
                            f"{where}: absorbed on a {r.meta.get('kind')}; only {', '.join(ABSORBABLE)} are absorbed"
                        )
                    if t and t.kind != "skill":
                        out.append(f"{where}: absorbed names a {t.kind}, not a skill")
                    if not locator:
                        out.append(
                            f"{where}: absorbed {absorbed!r} has no locator after '#'"
                        )
            elif r.kind == "skill":
                state = r.meta.get("state")
                if state not in STATES:
                    out.append(f"{where}: state {state!r} not in {', '.join(STATES)}")
                override = r.meta.get("override")
                if override:
                    src = self.records.get(str(override))
                    if src and src.kind != "source":
                        out.append(
                            f"{where}: override names a {src.kind}, not a source"
                        )
                for gate in as_list(r.meta.get("gates")):
                    g = as_dict(gate)
                    if g is None or g.get("outcome") not in (
                        "pass",
                        "fail",
                    ):
                        out.append(
                            f"{where}: gate {gate!r} needs source and outcome pass|fail"
                        )
        for path, kind, origin in self.unregistered(registered):
            out.append(f"unregistered {kind} from {origin}: {rel(path)}")
        return out

    def evidence(self, skill: Record) -> str:
        """One line: gate outcomes by source kind, and the last gate."""
        counts: dict[str, list[int]] = {}
        gates = [g for g in map(as_dict, as_list(skill.meta.get("gates"))) if g]
        for g in gates:
            src = self.records.get(str(g.get("source")))
            kind = str(src.meta.get("kind")) if src else "unknown"
            c = counts.setdefault(kind, [0, 0])
            c[0 if g.get("outcome") == "pass" else 1] += 1
        if not gates:
            return "no gate yet"
        parts = [
            f"{k} {p} pass" + (f", {f} fail" if f else "")
            for k, (p, f) in sorted(counts.items())
        ]
        last = gates[-1]
        return "; ".join(parts) + f"; last {last.get('source')} ({last.get('outcome')})"

    def check_covers(self) -> list[str]:
        """Problems in `covers` declarations: wrong kind, bad or empty patterns."""
        out: list[str] = []
        for r in self.by_kind("source"):
            patterns = as_list(r.meta.get("covers"))
            if not patterns:
                continue
            where = rel(r.path)
            if r.meta.get("kind") != "run":
                out.append(
                    f"{where}: covers on a source of kind {r.meta.get('kind')!r}, only run sources may cover outputs"
                )
                continue
            for pattern in patterns:
                if not valid_pattern(pattern):
                    out.append(
                        f"{where}: covers pattern {pattern!r} must be a relative glob without '..'"
                    )
                elif not any(self.root.glob(str(pattern))):
                    out.append(
                        f"{where}: covers pattern {pattern!r} matches no file under the root"
                    )
        return out

    def covered(self) -> set[str]:
        """Absolute paths matched by the `covers` patterns of run sources."""
        out: set[str] = set()
        for r in self.by_kind("source"):
            if r.meta.get("kind") != "run":
                continue
            for pattern in as_list(r.meta.get("covers")):
                if valid_pattern(pattern):
                    out.update(
                        os.path.normpath(os.path.abspath(str(m)))
                        for m in self.root.glob(str(pattern))
                    )
        return out

    def source_key(self, r: Record) -> str:
        p = r.meta.get("path")
        return os.path.normpath(os.path.abspath(str(p))) if p else ""

    def unregistered(self, registered: set[str]) -> list[tuple[Path, str, str]]:
        """Artifacts under the root with no source manifest."""
        out: list[tuple[Path, str, str]] = []
        if not self.root.is_dir():
            return out
        covered = self.covered()
        for sub in sorted(self.root.iterdir()):
            if not sub.is_dir() or sub.name == "skill-wiki":
                continue
            prod = self.producers.get(sub.name)
            kind = prod.kind if prod else "document"
            if prod and prod.per_directory:
                candidates = [p for p in sorted(sub.iterdir()) if p.is_dir()]
            else:
                candidates = [p for p in sorted(sub.rglob("*")) if p.is_file()]
            for p in candidates:
                key = os.path.normpath(os.path.abspath(str(p)))
                if key in registered or is_covered(key, covered):
                    continue
                out.append((p, kind, sub.name))
        return out

    def backlinks(self, target: str) -> list[tuple[Record, str]]:
        out: list[tuple[Record, str]] = []
        for r in self.records.values():
            for relation, t in r.links():
                if t == target:
                    out.append((r, relation))
        return sorted(out, key=lambda x: (x[0].kind, x[0].id))


def valid_pattern(pattern: Any) -> bool:
    text = str(pattern)
    return bool(text) and not os.path.isabs(text) and ".." not in Path(text).parts


def is_covered(key: str, covered: set[str]) -> bool:
    """True when the path or one of its parent directories was matched."""
    path = Path(key)
    return any(str(p) in covered for p in (path, *path.parents))


def rel(path: Path) -> str:
    try:
        return os.path.relpath(path)
    except ValueError:
        return str(path)


# ---------------------------------------------------------------- register


def draft_source(
    wiki: Wiki, path: Path, kind: str, origin: str, sid: str | None
) -> Path:
    stem = path.name if path.is_dir() else path.stem
    stamp = STAMP.search(path.name)
    prod = wiki.producers.get(path.parent.name)
    if sid is None:
        if prod and prod.per_directory and path.is_dir():
            sid = slugify(stem.removesuffix(prod.strip)) + "-" + kind
        elif stamp:
            sid = (
                slugify(stem.replace(stamp.group(1), "")) + "-" + stamp.group(1).lower()
            )
        else:
            sid = slugify(stem)
    date = (
        time.strftime("%Y-%m-%d", time.strptime(stamp.group(1), "%Y%m%dT%H%M%SZ"))
        if stamp
        else (time.strftime("%Y-%m-%d", time.gmtime(path.stat().st_mtime)))
    )
    out = wiki.dir / "sources" / f"{sid}.md"
    if out.exists():
        raise SystemExit(f"refusing to overwrite {rel(out)}")
    meta: dict[str, Any] = {
        "id": sid,
        "kind": kind,
        "path": rel(path),
        "origin": origin,
        "platforms": [],
        "date": date,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(
        "---\n" + yaml.safe_dump(meta, sort_keys=False, allow_unicode=True) + "---\n\n"
        f"Registered by `wiki.py register` on {today()}; summary and platforms to be filled.\n",
        encoding="utf-8",
    )
    return out


def cmd_register(args: argparse.Namespace) -> int:
    wiki = Wiki(args.root)
    wiki.load()
    registered = {wiki.source_key(r) for r in wiki.by_kind("source")}
    written: list[Path] = []
    if args.kind and args.kind not in wiki.source_kinds:
        print(
            f"kind {args.kind!r} not in {', '.join(wiki.source_kinds)}", file=sys.stderr
        )
        return 1
    for p in cast("list[str]", args.path or []):
        path = Path(p)
        if not path.exists():
            print(f"no such path: {p}", file=sys.stderr)
            return 1
        if os.path.normpath(os.path.abspath(str(path))) in registered:
            print(f"already registered: {p}", file=sys.stderr)
            continue
        written.append(
            draft_source(
                wiki, path, args.kind or "document", args.origin or "user", args.id
            )
        )
    if not args.path:
        for path, kind, origin in wiki.unregistered(registered):
            written.append(draft_source(wiki, path, kind, origin, None))
    for w in written:
        print(w.stem)
    return 0


# ------------------------------------------------------------------- index


def index_markdown(wiki: Wiki) -> str:
    lines = [
        "# Skill wiki index",
        "",
        "Generated by `wiki.py index`; edit the records, not this file.",
        "",
    ]
    skills = wiki.by_kind("skill")
    lines += [
        "## Skills",
        "",
        "| Skill | Plugin | State | Override | Derived from | Gates |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for s in skills:
        gates = ", ".join(
            f"{g.get('source')} ({g.get('outcome')})"
            for g in map(as_dict, as_list(s.meta.get("gates")))
            if g is not None
        )
        lines.append(
            f"| {s.id} | {s.meta.get('plugin') or ''} | {s.meta.get('state', '')} | {s.meta.get('override') or ''} | "
            f"{', '.join(map(str, as_list(s.meta.get('derived-from'))))} | {gates} |"
        )
    learnings = wiki.by_kind("learning")
    lines += ["", "## Learnings by tag", ""]
    by_tag: dict[str, list[Record]] = {}
    for l in learnings:
        for t in as_list(l.meta.get("tags")) or ["untagged"]:
            by_tag.setdefault(str(t), []).append(l)
    for tag in sorted(by_tag):
        lines.append(f"### {tag}")
        lines.append("")
        for l in by_tag[tag]:
            affects = ", ".join(map(str, as_list(l.meta.get("affects"))))
            lines.append(
                f"- {l.id}: {l.meta.get('title', '')}"
                + (f" (affects {affects})" if affects else "")
                + (
                    f" (absorbed into {l.meta['absorbed']})"
                    if l.meta.get("absorbed")
                    else ""
                )
            )
        lines.append("")
    lines += ["## Learnings by platform", ""]
    by_platform: dict[str, list[Record]] = {}
    for l in learnings:
        for p in as_list(l.meta.get("platforms")):
            by_platform.setdefault(str(p), []).append(l)
    for p in sorted(by_platform):
        lines.append(f"- {p}: " + ", ".join(l.id for l in by_platform[p]))
    lines += [
        "",
        "## Sources",
        "",
        "| Id | Kind | Origin | Date | Path |",
        "| --- | --- | --- | --- | --- |",
    ]
    for s in wiki.by_kind("source"):
        lines.append(
            f"| {s.id} | {s.meta.get('kind', '')} | {s.meta.get('origin', '')} | {s.meta.get('date', '')} | `{s.meta.get('path', '')}` |"
        )
    return "\n".join(lines) + "\n"


def mermaid(wiki: Wiki, target: str) -> str:
    if target not in wiki.records:
        raise SystemExit(f"unknown id {target!r}")
    edges: set[tuple[str, str, str]] = set()
    nodes: set[str] = {target}
    for relation, t in wiki.records[target].links():
        edges.add((target, relation, t))
        nodes.add(t)
    for r, relation in wiki.backlinks(target):
        edges.add((r.id, relation, target))
        nodes.add(r.id)
    shape = {"source": ("[(", ")]"), "learning": ("([", "])"), "skill": ("[", "]")}
    out = ["graph LR"]
    for n in sorted(nodes):
        kind = wiki.records[n].kind if n in wiki.records else "skill"
        a, b = shape[kind]
        out.append(f'  {n.replace("-", "_")}{a}"{n}"{b}')
    for a, relation, b in sorted(edges):
        out.append(f"  {a.replace('-', '_')} -->|{relation}| {b.replace('-', '_')}")
    return "\n".join(out) + "\n"


def cmd_index(args: argparse.Namespace) -> int:
    wiki = Wiki(args.root)
    wiki.load()
    if args.mermaid:
        sys.stdout.write(mermaid(wiki, args.mermaid))
        return 0
    problems = wiki.check()
    (wiki.dir).mkdir(parents=True, exist_ok=True)
    (wiki.dir / "index.md").write_text(index_markdown(wiki), encoding="utf-8")
    counts = {k: len(wiki.by_kind(k)) for k in ("source", "learning", "skill")}
    print(
        f"index.md written: {counts['source']} sources, {counts['learning']} learnings, {counts['skill']} skills"
    )
    for p in problems:
        print(p, file=sys.stderr)
    return 1 if problems else 0


# -------------------------------------------------------------------- show


def cmd_show(args: argparse.Namespace) -> int:
    wiki = Wiki(args.root)
    wiki.load()
    r = wiki.records.get(args.id)
    if not r:
        print(f"unknown id {args.id!r}", file=sys.stderr)
        return 1
    print(f"# {r.kind}: {r.id}  ({rel(r.path)})")
    print(yaml.safe_dump(r.meta, sort_keys=False, allow_unicode=True).rstrip())
    if r.kind == "skill":
        print(f"evidence: {wiki.evidence(r)}")
    body = r.body.strip()
    if body:
        print()
        print(body)
    outgoing = r.links()
    if outgoing:
        print("\n## Links out")
        for relation, t in outgoing:
            tr = wiki.records.get(t)
            label = (
                f"{tr.kind}: {tr.meta.get('title') or ''}".rstrip(": ")
                if tr
                else "unknown"
            )
            print(f"- {relation} -> {t}  [{label}]")
    incoming = wiki.backlinks(r.id)
    if incoming:
        print("\n## Links in")
        for src, relation in incoming:
            print(
                f"- {src.id} ({src.kind}) --{relation}--> {r.id}: {src.meta.get('title', '')}".rstrip(
                    ": "
                )
            )
    return 0


# ------------------------------------------------------------------- brief


def first_paragraph(body: str) -> str:
    text = body.strip()
    return text.split("\n\n", 1)[0].replace("\n", " ") if text else ""


def cmd_brief(args: argparse.Namespace) -> int:
    wiki = Wiki(args.root)
    wiki.load()
    skills = list(args.skill or [])
    platforms = set(args.platform or [])
    print(
        f"# Briefing: skills {', '.join(skills) or '-'}; platforms {', '.join(sorted(platforms)) or '-'}"
    )
    retired = {s.id for s in wiki.by_kind("skill") if s.meta.get("state") == "retired"}
    for name in skills:
        s = wiki.records.get(name)
        if not s or s.kind != "skill":
            print(f"\n## {name}: no skill record")
            continue
        state = str(s.meta.get("state", "?"))
        if s.meta.get("override"):
            state += f" (override {s.meta['override']})"
        print(f"\n## {name}: {state}")
        print(f"evidence: {wiki.evidence(s)}")
        summary = first_paragraph(s.body)
        if summary:
            print(summary)
    chosen: list[Record] = []
    hidden = 0
    for l in wiki.by_kind("learning"):
        affects = {str(a) for a in as_list(l.meta.get("affects"))}
        plats = {str(p) for p in as_list(l.meta.get("platforms"))}
        if not (affects & set(skills) or plats & platforms):
            continue
        if not args.all and (
            l.meta.get("absorbed") or (affects and affects <= retired)
        ):
            hidden += 1
            continue
        chosen.append(l)
    for kind in LEARNING_KINDS:
        group = [l for l in chosen if l.meta.get("kind") == kind]
        if kind == "proposal":
            group = [l for l in group if l.meta.get("status", "open") == "open"]
        if not group:
            continue
        print(f"\n## {kind}s" if kind != "proposal" else "\n## open proposals")
        for l in group:
            tags = ", ".join(
                f"{k}: {', '.join(map(str, as_list(l.meta.get(k))))}"
                for k in ("affects", "platforms")
                if as_list(l.meta.get(k))
            )
            print(f"\n### {l.meta.get('title', l.id)}  [{l.id}]")
            if tags:
                print(tags)
            rule = first_paragraph(l.body)
            if rule:
                print(rule)
            print("evidence: " + ", ".join(map(str, as_list(l.meta.get("evidence")))))
    if not chosen:
        print("\nNo learnings touch these skills or platforms yet.")
    if hidden:
        print(
            f"\n{hidden} absorbed or retired-only learning(s) left out; --all shows them."
        )
    return 0


# -------------------------------------------------------------------- lint


def cmd_lint(args: argparse.Namespace) -> int:
    wiki = Wiki(args.root)
    wiki.load()
    problems = wiki.check()
    for p in problems:
        print(p)
    print(f"{len(problems)} problem(s)")
    return 1 if problems else 0


# -------------------------------------------------------------------- main


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument(
        "--root",
        type=Path,
        default=artifacts_root(),
        help="artifacts root (default: AGENT_ARTIFACTS_DIR)",
    )
    sub = ap.add_subparsers(dest="command", required=True)
    reg = sub.add_parser(
        "register", help="draft source manifests for unregistered artifacts"
    )
    reg.add_argument(
        "--path",
        action="append",
        help="register this path instead of scanning the root",
    )
    reg.add_argument(
        "--kind",
        help="kind for --path, a default or configured kind (default: document)",
    )
    reg.add_argument("--id", help="id for --path (default: derived from the file name)")
    reg.add_argument("--origin", help="origin for --path (default: user)")
    reg.set_defaults(fn=cmd_register)
    idx = sub.add_parser("index", help="validate records and write index.md")
    idx.add_argument(
        "--mermaid", metavar="ID", help="print the graph around ID instead"
    )
    idx.set_defaults(fn=cmd_index)
    sh = sub.add_parser("show", help="print one record and its links")
    sh.add_argument("id")
    sh.set_defaults(fn=cmd_show)
    ln = sub.add_parser("lint", help="report problems; exit 1 if any")
    ln.set_defaults(fn=cmd_lint)
    br = sub.add_parser("brief", help="what is known about some skills and platforms")
    br.add_argument("--skill", action="append", help="a skill id (repeatable)")
    br.add_argument("--platform", action="append", help="a platform (repeatable)")
    br.add_argument(
        "--all", action="store_true", help="include absorbed and retired-only learnings"
    )
    br.set_defaults(fn=cmd_brief)
    args = ap.parse_args(argv)
    if inside_artifacts(Path.cwd()):
        print(
            f"wiki.py: refusing to run from {Path.cwd()}, inside the artifacts"
            " root; run from the project root or set AGENT_ARTIFACTS_DIR",
            file=sys.stderr,
        )
        return 2
    if args.command == "register" and args.id and len(args.path or []) != 1:
        ap.error("--id needs exactly one --path")
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
