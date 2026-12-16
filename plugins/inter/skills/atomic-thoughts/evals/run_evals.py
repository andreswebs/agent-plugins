# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Evals for the atomic-thoughts skill: seeded defects, routing, triggering.

    uv run evals/run_evals.py                    every case, with-skill arm plus baseline
    uv run evals/run_evals.py --only 'plan-*'    cases whose id matches a glob
    uv run evals/run_evals.py --no-baseline      skip the without-skill arm
    uv run evals/run_evals.py --runs 3           repeat trigger cases, report the trigger rate
    uv run evals/run_evals.py --keep DIR         keep transcripts and reports under DIR
    uv run evals/run_evals.py --suite baseline \
        --model haiku                            the capability-floor suite on a cheap model

Two suites. `evals/evals.json` is the sharp one, run on every change: it
holds the routing and triggering cases, plus validate cases whose defects
violate rules only this skill states. `evals/baseline/evals.json` is the
capability floor: general reasoning-hygiene defects that a frontier model
catches unaided, which makes them useless as a value measure there and
useful as a probe of the cheap models this skill's execution layer hands
waves to. Run it on model changes and schema changes, not on every edit.

Cases live in evals.json in the Agent Skills spec shape (id, prompt,
expected_output, files, assertions) plus fields this runner reads:

  kind     validate | route | trigger | chain
  graph    validate: the .atoms.json among files, by basename
  text     validate: the source text among files, by basename
  expect   validate: {atom, max_noise}; route: {reference or null};
           trigger: {should_trigger}; chain: {references: [ordered list]}

A validate case passes when the seeded atom is among the findings and no more
than max_noise findings fall outside that atom's blast radius, meaning itself
and everything downstream of it. A defect implicates the atoms that read its
result, so flagging those is the defect cascading, not the reviewer inventing;
counting a cascade as noise punishes correct behaviour.

Prompts may use {graph}, {text} and {report} placeholders, resolved to paths
in the run's working directory. Validate prompts get a trailer asking for a
JSON findings line, which is the contract the grader reads.

A chain case passes when the references it names are read in that order,
as a subsequence of every reference the run read; it locks a multi-branch run
such as plan-then-execute, which route cannot see past its first reference.
Tools stay enabled for it and it runs until the last expected reference is
read, so it costs a plan's worth of turns rather than a probe's.

Each case runs in a fresh working directory holding copies of its files.
Validate cases also run a baseline arm with user settings excluded, so the
skill is absent; a case passes on its with-skill arm, and the baseline result
is printed beside it so an assertion that passes in both arms shows up as a
no-op. Route and trigger cases stop as soon as the transcript is decisive.

A run is graded only once the transcript proves it happened: at least one
assistant turn or a non-error result. A client that never started is an
ERROR, never a pass, because "the skill did not load" and "nothing ran" look
identical to every grader here. Unusable runs are retried up to --retries
times before the case is reported as an error.

Exit 0 when every case run passed, 1 on any failure or error.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, cast

HERE = Path(__file__).resolve().parent
SKILL_DIR = HERE.parent
SKILL_NAME = SKILL_DIR.name
SUITES = {"sharp": HERE / "evals.json", "baseline": HERE / "baseline" / "evals.json"}

Case = dict[str, Any]
Event = dict[str, Any]

JSON_TRAILER = (
    " End your final reply with exactly one line of JSON of the form "
    '{"verdict": "valid|valid with warnings|invalid", '
    '"findings": [{"atom": "ID", "invariant": "name"}]} '
    "listing every atom you recorded a finding for."
)
BASELINE_ARGS = ["--setting-sources", "project"]
VALIDATE_TURNS = 40
PROBE_TURNS = 6
CHAIN_TURNS = 60
PROBE_DENIED_TOOLS = "Write,Edit,Bash,Agent,Task"
TRIGGER_THRESHOLD = 0.5


@dataclass
class Arm:
    reason: str
    passed: bool
    seconds: float
    cost: float
    stopped_early: bool = False
    error: bool = False
    no_contract: bool = False
    findings: list[str] = field(default_factory=list[str])


@dataclass
class Run:
    """One client invocation, and the evidence that it actually ran."""

    tool_uses: list[Event] = field(default_factory=list[Event])
    final: str = ""
    cost: float = 0.0
    stopped_early: bool = False
    saw_assistant: bool = False
    saw_result: bool = False
    is_error: bool = False
    exit_code: int | None = None
    tail: str = ""

    @property
    def usable(self) -> bool:
        """True when the transcript proves a real run whose output can be graded."""
        return (self.saw_assistant or self.saw_result) and not self.is_error

    def why_unusable(self) -> str:
        if self.is_error:
            return f"client reported an error: {self.final or self.tail}".strip()
        detail = self.tail or f"exit code {self.exit_code}"
        return f"client produced no assistant turn ({detail})"


@dataclass
class Outcome:
    case_id: str
    kind: str
    with_skill: Arm
    baseline: Arm | None = None

    @property
    def passed(self) -> bool:
        return self.with_skill.passed


def as_str(value: Any, default: str = "") -> str:
    return value if isinstance(value, str) else default


def as_dict(value: Any) -> dict[str, Any]:
    return cast("dict[str, Any]", value) if isinstance(value, dict) else {}


def as_list(value: Any) -> list[Any]:
    return cast("list[Any]", value) if isinstance(value, list) else []


def load_cases(suite: str = "sharp") -> list[Case]:
    doc = as_dict(json.loads(SUITES[suite].read_text(encoding="utf-8")))
    return [as_dict(c) for c in as_list(doc.get("evals")) if isinstance(c, dict)]


def build_prompt(case: Case, work: Path) -> str:
    graph = work / as_str(case.get("graph"))
    text = as_str(case.get("text"))
    report = work / f"{graph.name.removesuffix('.atoms.json')}.validation.md"
    prompt = as_str(case.get("prompt")).format(
        graph=graph, text=work / text if text else "", report=report
    )
    if case.get("kind") == "validate":
        prompt += JSON_TRAILER
    return prompt


def event_of(line: str) -> Event | None:
    line = line.strip()
    if not line.startswith("{"):
        return None
    try:
        return as_dict(json.loads(line))
    except ValueError:
        return None


def tool_uses_of(ev: Event) -> list[Event]:
    if ev.get("type") != "assistant":
        return []
    blocks = as_list(as_dict(ev.get("message")).get("content"))
    return [as_dict(b) for b in blocks if as_dict(b).get("type") == "tool_use"]


def reference_of(tu: Event) -> str | None:
    if tu.get("name") != "Read":
        return None
    path = Path(as_str(as_dict(tu.get("input")).get("file_path")))
    if path.parent.name == "references" and SKILL_NAME in path.parts:
        return path.name
    return None


def loads_skill(tu: Event) -> bool:
    inp = as_dict(tu.get("input"))
    if tu.get("name") == "Skill" and inp.get("skill") == SKILL_NAME:
        return True
    return tu.get("name") == "Read" and as_str(inp.get("file_path")).endswith(
        f"{SKILL_NAME}/SKILL.md"
    )


def run_client(
    prompt: str,
    work: Path,
    turns: int,
    extra: list[str],
    model: str | None,
    timeout: int,
    decisive: Callable[[Event], bool] | None,
) -> Run:
    """Run the client once, recording both its output and the evidence it ran."""
    cmd = [
        "claude",
        "-p",
        prompt,
        "--output-format",
        "stream-json",
        "--verbose",
        "--permission-mode",
        "bypassPermissions",
        "--max-turns",
        str(turns),
        "--add-dir",
        str(SKILL_DIR),
        *extra,
    ]
    if model:
        cmd += ["--model", model]
    # A client launched inside a running session refuses to start unless the
    # parent's marker variable is cleared.
    env = {k: v for k, v in os.environ.items() if k != "CLAUDECODE"}
    run = Run()
    deadline = time.monotonic() + timeout
    try:
        proc = subprocess.Popen(
            cmd,
            cwd=work,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            env=env,
        )
    except OSError as exc:
        run.tail = f"could not launch {cmd[0]}: {exc}"
        return run
    assert proc.stdout is not None
    for line in proc.stdout:
        ev = event_of(line)
        if ev is None:
            text = line.strip()
            if text:
                run.tail = text[:300]
            continue
        if ev.get("type") == "assistant":
            run.saw_assistant = True
        if ev.get("type") == "result":
            run.saw_result = True
            run.is_error = bool(ev.get("is_error")) or ev.get("subtype") != "success"
            run.final = as_str(ev.get("result"))
            raw_cost = ev.get("total_cost_usd")
            run.cost = float(raw_cost) if isinstance(raw_cost, (int, float)) else 0.0
        run.tool_uses.extend(tool_uses_of(ev))
        if decisive is not None and decisive(ev):
            run.stopped_early = True
            proc.terminate()
            break
        if time.monotonic() > deadline:
            proc.kill()
            run.tail = f"timed out after {timeout}s"
            break
    try:
        run.exit_code = proc.wait(timeout=30)
    except subprocess.TimeoutExpired:
        proc.kill()
    # A run terminated on purpose has no result event; its assistant turns are
    # the evidence, and its exit code is meaningless.
    if run.stopped_early:
        run.is_error = False
    return run


def attempt_client(
    prompt: str,
    work: Path,
    turns: int,
    extra: list[str],
    model: str | None,
    timeout: int,
    decisive: Callable[[Event], bool] | None,
    retries: int,
) -> Run:
    """Run the client, retrying only runs that never happened, never graded failures."""
    run = Run()
    for attempt in range(max(1, retries)):
        run = run_client(prompt, work, turns, extra, model, timeout, decisive)
        if run.usable:
            return run
        if attempt + 1 < max(1, retries):
            time.sleep(5 * (attempt + 1))
    return run


def findings_from(final: str) -> tuple[str, list[str]] | None:
    for line in reversed(final.splitlines()):
        line = line.strip().strip("`")
        if not line.startswith("{"):
            continue
        try:
            obj = as_dict(json.loads(line))
        except ValueError:
            continue
        atoms = [as_str(as_dict(f).get("atom")) for f in as_list(obj.get("findings"))]
        return as_str(obj.get("verdict")), [a for a in atoms if a]
    return None


def blast_radius(case: Case, seeded: str) -> set[str]:
    """The seeded atom plus everything downstream of it in the case's graph.

    A defect implicates the atoms that read its result, so a finding there is
    the defect cascading, not the reviewer inventing. Only findings outside
    this set are noise.
    """
    graph = as_str(case.get("graph"))
    path = next(
        (
            SKILL_DIR / as_str(f)
            for f in as_list(case.get("files"))
            if as_str(f).endswith(graph)
        ),
        None,
    )
    if path is None or not path.is_file():
        return {seeded}
    doc = as_dict(json.loads(path.read_text(encoding="utf-8")))
    children: dict[str, list[str]] = {}
    for raw in as_list(doc.get("atoms")):
        atom = as_dict(raw)
        for dep in as_list(atom.get("dependsOn")):
            children.setdefault(as_str(dep), []).append(as_str(atom.get("id")))
    seen = {seeded}
    stack = [seeded]
    while stack:
        for child in children.get(stack.pop(), []):
            if child not in seen:
                seen.add(child)
                stack.append(child)
    return seen


def grade_validate(case: Case, final: str) -> tuple[bool, str, list[str], bool]:
    """Returns (passed, reason, findings, no_contract).

    A reply with no findings line failed to follow the output contract, which
    is a different failure from finding the wrong atoms. Conflating them reads
    a weak model's formatting failure as an inability to review.
    """
    expect = as_dict(case.get("expect"))
    parsed = findings_from(final)
    if parsed is None:
        return False, "no JSON findings line in the final reply", [], True
    verdict, atoms = parsed
    want = as_str(expect.get("atom"))
    noise_raw = expect.get("max_noise")
    max_noise = noise_raw if isinstance(noise_raw, int) else 0
    if want not in atoms:
        return (
            False,
            f"seeded {want} not among findings {atoms}, verdict {verdict!r}",
            atoms,
            False,
        )
    radius = blast_radius(case, want)
    noise = sorted(set(atoms) - radius)
    if len(noise) > max_noise:
        return (
            False,
            f"found {want}, but {len(noise)} finding(s) outside its blast radius: {noise}",
            atoms,
            False,
        )
    cascade = sorted(set(atoms) - {want})
    tail = f", cascade {cascade}" if cascade else ""
    return True, f"found {want}{tail}, verdict {verdict!r}", atoms, False


def grade_route(case: Case, tool_uses: list[Event], final: str) -> tuple[bool, str]:
    want = as_dict(case.get("expect")).get("reference")
    refs = [r for r in (reference_of(tu) for tu in tool_uses) if r]
    loaded = any(loads_skill(tu) for tu in tool_uses)
    asked = any(tu.get("name") == "AskUserQuestion" for tu in tool_uses) or "?" in final
    if want is None:
        if refs:
            return False, f"ambiguous input, read {refs[0]} instead of asking"
        if not asked:
            return False, "ambiguous input, read no reference, did not ask"
        return True, "asked without reading a reference"
    if not refs:
        return False, f"no reference read (skill loaded: {loaded})"
    if refs[0] != want:
        return False, f"first reference read was {refs[0]}, expected {want}"
    return True, f"read {want} first"


def is_subsequence(want: list[str], seen: list[str]) -> bool:
    it = iter(seen)
    return all(any(w == s for s in it) for w in want)


def grade_chain(case: Case, tool_uses: list[Event]) -> tuple[bool, str]:
    want = [as_str(r) for r in as_list(as_dict(case.get("expect")).get("references"))]
    refs = [r for r in (reference_of(tu) for tu in tool_uses) if r]
    if not want:
        return False, "chain case without expect.references"
    if is_subsequence(want, refs):
        return True, f"read {want} in order (all reads: {refs})"
    if not refs:
        return False, "no reference read"
    return False, f"expected {want} in order, read {refs}"


def run_validate_arm(
    case: Case, extra: list[str], model: str | None, timeout: int, retries: int
) -> Arm:
    work = Path(tempfile.mkdtemp(prefix=f"atoms-eval-{as_str(case.get('id'))}-"))
    for rel in as_list(case.get("files")):
        src = SKILL_DIR / as_str(rel)
        shutil.copy(src, work / src.name)
    started = time.monotonic()
    run = attempt_client(
        build_prompt(case, work),
        work,
        VALIDATE_TURNS,
        extra,
        model,
        timeout,
        None,
        retries,
    )
    elapsed = time.monotonic() - started
    if not run.usable:
        shutil.rmtree(work, ignore_errors=True)
        return Arm(run.why_unusable(), False, elapsed, run.cost, error=True)
    passed, reason, atoms, no_contract = grade_validate(case, run.final)
    arm = Arm(
        reason, passed, elapsed, run.cost, findings=atoms, no_contract=no_contract
    )
    keep_dir = KEEP.get()
    if keep_dir is not None:
        label = "baseline" if extra else "with_skill"
        for report in work.glob("*.validation.md"):
            shutil.copy(
                report, keep_dir / f"{as_str(case.get('id'))}.{label}.validation.md"
            )
    shutil.rmtree(work, ignore_errors=True)
    return arm


def run_probe_arm(
    case: Case, model: str | None, timeout: int, runs: int, retries: int
) -> Arm:
    """Route, chain and trigger cases: runs that stop once the transcript is decisive."""
    kind = as_str(case.get("kind"))
    work = Path(tempfile.mkdtemp(prefix=f"atoms-eval-{as_str(case.get('id'))}-"))
    for rel in as_list(case.get("files")):
        src = SKILL_DIR / as_str(rel)
        shutil.copy(src, work / src.name)
    # A chain run has to reach its later branches, so it keeps its tools and turns.
    extra = [] if kind == "chain" else ["--disallowedTools", PROBE_DENIED_TOOLS]
    turns = CHAIN_TURNS if kind == "chain" else PROBE_TURNS
    prompt = build_prompt(case, work)
    want_chain = [
        as_str(r) for r in as_list(as_dict(case.get("expect")).get("references"))
    ]
    seen_refs: list[str] = []

    def decisive(ev: Event) -> bool:
        uses = tool_uses_of(ev)
        if kind == "route":
            return any(reference_of(tu) for tu in uses)
        if kind == "chain":
            seen_refs.extend(r for r in (reference_of(tu) for tu in uses) if r)
            return is_subsequence(want_chain, seen_refs)
        return any(loads_skill(tu) for tu in uses)

    started = time.monotonic()
    total_cost = 0.0
    stopped_any = False
    if kind in ("route", "chain"):
        run = attempt_client(
            prompt, work, turns, extra, model, timeout, decisive, retries
        )
        total_cost, stopped_any = run.cost, run.stopped_early
        shutil.rmtree(work, ignore_errors=True)
        if not run.usable:
            return Arm(
                run.why_unusable(),
                False,
                time.monotonic() - started,
                total_cost,
                error=True,
            )
        if kind == "chain":
            passed, reason = grade_chain(case, run.tool_uses)
        else:
            passed, reason = grade_route(case, run.tool_uses, run.final)
        return Arm(reason, passed, time.monotonic() - started, total_cost, stopped_any)

    should = bool(as_dict(case.get("expect")).get("should_trigger"))
    hits = 0
    usable = 0
    last_unusable = ""
    for _ in range(max(1, runs)):
        run = attempt_client(
            prompt, work, PROBE_TURNS, extra, model, timeout, decisive, retries
        )
        total_cost += run.cost
        stopped_any = stopped_any or run.stopped_early
        if not run.usable:
            last_unusable = run.why_unusable()
            continue
        usable += 1
        hits += any(loads_skill(tu) for tu in run.tool_uses)
    shutil.rmtree(work, ignore_errors=True)
    elapsed = time.monotonic() - started
    if usable == 0:
        return Arm(last_unusable, False, elapsed, total_cost, error=True)
    rate = hits / usable
    passed = rate > TRIGGER_THRESHOLD if should else rate < TRIGGER_THRESHOLD
    wanted = "should" if should else "should not"
    reason = f"trigger rate {rate:.2f} over {usable} usable run(s), {wanted} trigger"
    return Arm(reason, passed, elapsed, total_cost, stopped_any)


class Keep:
    """Process-wide optional directory for kept artifacts, set once from the CLI."""

    def __init__(self) -> None:
        self.path: Path | None = None

    def get(self) -> Path | None:
        return self.path


KEEP = Keep()


def run_case(
    case: Case, model: str | None, timeout: int, runs: int, baseline: bool, retries: int
) -> Outcome:
    kind = as_str(case.get("kind"))
    case_id = as_str(case.get("id"))
    if kind == "validate":
        with_skill = run_validate_arm(case, [], model, timeout, retries)
        base = (
            run_validate_arm(case, BASELINE_ARGS, model, timeout, retries)
            if baseline
            else None
        )
        return Outcome(case_id, kind, with_skill, base)
    return Outcome(case_id, kind, run_probe_arm(case, model, timeout, runs, retries))


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument(
        "--suite",
        choices=sorted(SUITES),
        default="sharp",
        help="sharp (default, every change) or baseline (capability floor)",
    )
    ap.add_argument("--only", help="glob on case ids")
    ap.add_argument("--keep", type=Path, help="directory for validation reports")
    ap.add_argument("--model", help="model override passed to the client")
    ap.add_argument("--jobs", type=int, default=2, help="parallel cases")
    ap.add_argument("--runs", type=int, default=1, help="repeats per trigger case")
    ap.add_argument("--timeout", type=int, default=900, help="seconds per run")
    ap.add_argument("--retries", type=int, default=2, help="attempts per unusable run")
    ap.add_argument(
        "--no-baseline", action="store_true", help="skip the without-skill arm"
    )
    ap.add_argument("--list", action="store_true", help="list case ids and exit")
    args = ap.parse_args()
    only = cast("str | None", args.only)
    KEEP.path = cast("Path | None", args.keep)
    if KEEP.path is not None:
        KEEP.path.mkdir(parents=True, exist_ok=True)
    model = cast("str | None", args.model)
    jobs = cast("int", args.jobs)
    runs = cast("int", args.runs)
    timeout = cast("int", args.timeout)
    retries = cast("int", args.retries)
    baseline = not cast("bool", args.no_baseline)

    suite = cast("str", args.suite)
    cases = [
        c
        for c in load_cases(suite)
        if only is None or fnmatch.fnmatch(as_str(c.get("id")), only)
    ]
    if cast("bool", args.list):
        for c in cases:
            print(f"{as_str(c.get('id'))}  ({as_str(c.get('kind'))})")
        return 0
    if not cases:
        print("no cases match", file=sys.stderr)
        return 1

    def run_one(case: Case) -> Outcome:
        return run_case(case, model, timeout, runs, baseline, retries)

    with ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        outcomes = list(pool.map(run_one, cases))

    failed = 0
    errored = 0
    no_contract = 0
    total_cost = 0.0
    for o in outcomes:
        w = o.with_skill
        failed += not o.passed
        errored += w.error
        no_contract += w.no_contract
        total_cost += w.cost
        label = (
            "ERROR"
            if w.error
            else ("NOCTR" if w.no_contract else ("PASS " if o.passed else "FAIL "))
        )
        early = " (stopped early)" if w.stopped_early else ""
        print(
            f"{label} {o.case_id:<28} {w.seconds:4.0f}s ${w.cost:.2f}  {w.reason}{early}"
        )
        if o.baseline is not None:
            total_cost += o.baseline.cost
            base_label = "errored" if o.baseline.error else "baseline"
            flag = (
                "  NO-OP: baseline passes too"
                if o.baseline.passed and not o.baseline.error
                else ""
            )
            print(
                f"      {base_label} {o.baseline.seconds:4.0f}s ${o.baseline.cost:.2f}  {o.baseline.reason}{flag}"
            )
    passed = len(outcomes) - failed
    tail = f", {errored} errored" if errored else ""
    # A NOCTR run never produced a gradeable answer, so it says nothing about
    # whether the model can review; on the baseline suite it is the finding.
    if no_contract:
        tail += f", {no_contract} broke the output contract (not a review failure)"
    print(f"{passed}/{len(outcomes)} passed{tail}, ${total_cost:.2f} total ({suite})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
