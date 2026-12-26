#!/usr/bin/env python3
"""Script steps of the cc- agents (#460).

Usage:
  cc_steps.py collect --repo DIR --base REF --profile FILE --out DIR [--head REF]
                      [--skip-measure]
  cc_steps.py step {scope,rules,gather,relate,measure,split} RUN_DIR
  cc_steps.py finish RUN_DIR

"collect" runs all steps into a new folder. "step" repeats one of them from the
files in that folder. No step calls an AI or changes the project. All text
comes from git objects, so untracked files are never read. The one exception is
the project's conf file. Only "measure" runs project code: lint and tests, in
throwaway copies.

The run folder holds copies of the code: keep it outside the project.
Formats: docs/architecture/cc-agents-step-contracts.md

"finish" checks the answers of the AI in the run folder and prints the report.

Exit codes: 0 done (also with gaps, see "status"), 1 a step failed, 2 usage,
3 "finish" has no result (see the report).
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import Callable, Dict, Tuple

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))  # python3 -I leaves the own folder out

# pylint: disable=wrong-import-position
from cc_base import Json, Run, StepError, start  # noqa: E402
from cc_collect import gather, relate, rules, scope, show_path, split  # noqa: E402
from cc_measure import measure  # noqa: E402
from cc_verify import finish  # noqa: E402

# ---- Command line ----

STEPS: Dict[str, Tuple[str, Callable[[Run], Json]]] = {
    "scope": ("scope", scope), "rules": ("rules", rules), "gather": ("material", gather),
    "relate": ("related", relate), "measure": ("measure", measure), "split": ("split", split),
}


def run_step(run: Run, name: str) -> Json:
    output, function = STEPS[name]
    try:
        return function(run)
    except (StepError, OSError, ValueError, KeyError) as error:
        reason = str(error) or type(error).__name__
        run.save(output, {"step": name.upper(), "format": 1, "status": "FAILED", "reason": reason})
        raise StepError(f"{name}: {reason}") from error


def collect(args: argparse.Namespace) -> None:
    run = start(args.repo, args.base, args.head, args.profile, args.out)
    if not run_step(run, "scope")["targets"]:
        print("nothing to review")
        return
    for name in ("rules", "gather", "relate"):
        run_step(run, name)
    if args.skip_measure:
        run.save("measure", {"step": "MEASURE", "format": 1, "status": "NOT_RUN", "reason": "lint and tests not run",
                             "results": [{"id": "X1", "tool": "lint and tests", "status": "NOT_RUN", "exit": None,
                                          "output": "", "reason": "switched off for this run"}]})
    else:
        run_step(run, "measure")
    result = run_step(run, "split")
    for package in result["packages"]:
        print(f"{package['id']}: {package['bytes']} bytes")
    for name in ("scope", "rules", "material", "related", "measure"):
        data = run.read(name)
        if data["status"] != "OK":
            print(f"{data['step']}: {data['status']}, {show_path(data['reason'])}")
    if result["left_out"]:
        print(f"left out for size: {', '.join(result['left_out'])}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Script steps of the cc- agents")
    commands = parser.add_subparsers(dest="command", required=True)
    every = commands.add_parser("collect", help="run all steps into a new folder")
    every.add_argument("--repo", type=Path, default=Path("."))
    every.add_argument("--base", default="main")
    every.add_argument("--head", default="HEAD")
    every.add_argument("--profile", type=Path, required=True)
    every.add_argument("--out", type=Path, required=True)
    every.add_argument("--skip-measure", action="store_true", help="run no lint and no tests")
    one = commands.add_parser("step", help="repeat one step")
    one.add_argument("name", choices=list(STEPS))
    one.add_argument("run", type=Path)
    last = commands.add_parser("finish", help="check the answers and write the report")
    last.add_argument("run", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "collect":
            collect(args)
        elif args.command == "finish":
            run = Run(args.run)
            verdict = finish(run)["verdict"]
            print((run.folder / "report.md").read_text(encoding="utf-8"), end="")
            return 3 if verdict == "no_result" else 0
        else:
            run_step(Run(args.run), args.name)
    except (StepError, OSError, ValueError) as error:
        print(f"cc_steps: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
