# /// script
# requires-python = ">=3.10"
# dependencies = ["pytest", "jsonschema"]
# ///
"""Golden tests for scripts/atoms_dag.py.

    uv run evals/test_goldens.py            run the suite
    uv run evals/test_goldens.py --update   regenerate every golden from current output

Each case is a command plus fixture arguments. The golden holds stdout, stderr
and the exit code. Commands run with the fixtures directory as working
directory so goldens never contain absolute paths.

The schema test validates every well-formed fixture against
assets/atoms.schema.json.
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

import jsonschema
import pytest

HERE = Path(__file__).resolve().parent
SCRIPT = HERE.parent / "scripts" / "atoms_dag.py"
ASSETS = HERE.parent / "assets"
FIXTURES = HERE / "files" / "fixtures"
GOLDENS = HERE / "goldens"

CASES: dict[str, list[str]] = {
    "formulations-check": ["check", "formulations.atoms.json"],
    "formulations-markdown": ["markdown", "formulations.atoms.json"],
    "formulations-mermaid": ["mermaid", "formulations.atoms.json"],
    "workplan-check": ["check", "workplan.atoms.json"],
    "workplan-markdown": ["markdown", "workplan.atoms.json"],
    "workplan-mermaid": ["mermaid", "workplan.atoms.json"],
    "workplan-waves": ["waves", "workplan.atoms.json"],
    "workplan-waves-state": [
        "waves",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
    ],
    "workplan-waves-state-failed": [
        "waves",
        "workplan.atoms.json",
        "--state",
        "workplan.state-failed.json",
    ],
    "workplan-waves-state-sentence": [
        "waves",
        "workplan.atoms.json",
        "--state",
        "workplan.state-sentence.json",
    ],
    "gated-check": ["check", "gated.atoms.json"],
    "gated-waves-state-a": [
        "waves",
        "gated.atoms.json",
        "--state",
        "gated.state-a.json",
    ],
    "warn-plan-check": ["check", "warn-plan.atoms.json"],
    "research-check": ["check", "research.atoms.json"],
    "research-markdown": ["markdown", "research.atoms.json"],
    "research-waves": ["waves", "research.atoms.json"],
    "contract-explicit": [
        "contract",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "--date",
        "2026-10-14",
    ],
    "contract-blocked": [
        "contract",
        "workplan.atoms.json",
        "--state",
        "workplan.state-failed.json",
        "--date",
        "2026-10-14",
    ],
    "contract-research": [
        "contract",
        "research.atoms.json",
        "--state",
        "research.state.json",
        "--date",
        "2026-10-14",
    ],
    "record-cite-quote-absent": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "A1",
        "--status",
        "done",
        "--result",
        "done",
        "--cite-file",
        "docs/export-runbook.md",
        "--quote",
        "a passage the runbook never says",
    ],
    "record-cite-quote-short": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "A1",
        "--status",
        "done",
        "--result",
        "done",
        "--cite-file",
        "docs/export-runbook.md",
        "--quote",
        "export",
    ],
    "record-cite-half": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "A1",
        "--status",
        "done",
        "--result",
        "done",
        "--quote",
        "The nightly export reads its source table",
    ],
    "bad-identity-check": ["check", "bad-identity.atoms.json"],
    "bad-subplan-run-check": ["check", "bad-subplan-run.atoms.json"],
    "bad-transitions-waves": [
        "waves",
        "research.atoms.json",
        "--state",
        "bad-transitions.state.json",
    ],
    "bad-cycle-check": ["check", "bad-cycle.atoms.json"],
    "bad-no-final-check": ["check", "bad-no-final.atoms.json"],
    "bad-when-label-check": ["check", "bad-when-label.atoms.json"],
    "bad-result-ref-check": ["check", "bad-result-ref.atoms.json"],
    "bad-plan-on-final-check": ["check", "bad-plan-on-final.atoms.json"],
    "research-artifacts-check": ["check", "research-artifacts.atoms.json"],
    "record-unknown-atom": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "Z9",
        "--status",
        "done",
        "--result",
        "anything",
    ],
    "record-decision-sentence": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "D1",
        "--status",
        "done",
        "--result",
        "The cause is the config.",
        "--force",
    ],
    "record-overwrite-refused": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "Q1",
        "--status",
        "done",
        "--result",
        "exports.orders_v3",
    ],
    "record-missing-result-file": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "A1",
        "--status",
        "done",
        "--result",
        "workplan.results/A1.md",
    ],
    "record-missing-result": [
        "record",
        "workplan.atoms.json",
        "--state",
        "workplan.state.json",
        "A1",
        "--status",
        "done",
    ],
}


def run(args: list[str]) -> str:
    proc = subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        cwd=FIXTURES,
        capture_output=True,
        text=True,
        check=False,
    )
    return f"{proc.stdout}{proc.stderr}exit: {proc.returncode}\n"


@pytest.mark.parametrize("name", sorted(CASES))
def test_golden(name: str) -> None:
    golden = GOLDENS / f"{name}.out"
    assert golden.is_file(), f"missing golden {golden.name}; run with --update"
    assert run(CASES[name]) == golden.read_text(encoding="utf-8")


def test_record_writes_state(tmp_path: Path) -> None:
    """The success path writes the state file, which no golden may do in the fixtures directory."""
    import json

    plan = tmp_path / "workplan.atoms.json"
    shutil.copy(FIXTURES / "workplan.atoms.json", plan)
    shutil.copy(
        FIXTURES / "workplan-subplan.atoms.json",
        tmp_path / "workplan-subplan.atoms.json",
    )
    state = tmp_path / "workplan.state.json"

    first = subprocess.run(
        [
            sys.executable,
            str(SCRIPT),
            "record",
            str(plan),
            "Q1",
            "--status",
            "done",
            "--result",
            "exports.orders_v2",
            "--date",
            "2026-10-14",
        ],
        cwd=tmp_path,
        capture_output=True,
        text=True,
        check=False,
    )
    assert first.returncode == 0, first.stdout + first.stderr
    assert first.stdout.startswith(f"created {state}")
    assert "next: ['Q2']" in first.stdout

    (tmp_path / "Q2.md").write_text(
        "Table exports.orders_v2 returns 0 rows.\n", encoding="utf-8"
    )
    second = subprocess.run(
        [
            sys.executable,
            str(SCRIPT),
            "record",
            str(plan),
            "Q2",
            "--status",
            "done",
            "--result",
            "Q2.md",
        ],
        cwd=tmp_path,
        capture_output=True,
        text=True,
        check=False,
    )
    assert second.returncode == 0, second.stdout + second.stderr
    assert "next: ['D1']" in second.stdout

    doc = json.loads(state.read_text(encoding="utf-8"))
    by_id = {a["id"]: a for a in doc["atoms"]}
    assert (
        by_id["Q1"]["status"] == "done" and by_id["Q1"]["result"] == "exports.orders_v2"
    )
    assert by_id["Q2"]["result"] == "Q2.md"
    assert by_id["Q1"]["recorded_at"] == "2026-10-14"
    assert "status" not in by_id["D1"]
    assert (
        by_id["N1"]["status"] == "done" and by_id["N1"]["result"] == by_id["N1"]["text"]
    )


WELL_FORMED = sorted(
    p.name
    for d in (FIXTURES, HERE / "files" / "sharp")
    for p in d.glob("*.atoms.json")
    if p.name != "bad-identity.atoms.json"
)


@pytest.mark.parametrize("name", WELL_FORMED)
def test_schema(name: str) -> None:
    schema = json.loads((ASSETS / "atoms.schema.json").read_text(encoding="utf-8"))
    path = next(
        p for d in (FIXTURES, HERE / "files" / "sharp") if (p := d / name).is_file()
    )
    jsonschema.validate(json.loads(path.read_text(encoding="utf-8")), schema)


def test_schema_refuses_bad_identity() -> None:
    schema = json.loads((ASSETS / "atoms.schema.json").read_text(encoding="utf-8"))
    bad = json.loads((FIXTURES / "bad-identity.atoms.json").read_text(encoding="utf-8"))
    with pytest.raises(jsonschema.ValidationError):
        jsonschema.validate(bad, schema)


def update() -> None:
    GOLDENS.mkdir(exist_ok=True)
    for name, args in CASES.items():
        (GOLDENS / f"{name}.out").write_text(run(args), encoding="utf-8")
        print(f"wrote {name}.out")


if __name__ == "__main__":
    if "--update" in sys.argv[1:]:
        update()
    else:
        sys.exit(pytest.main([__file__, "-q", *sys.argv[1:]]))
