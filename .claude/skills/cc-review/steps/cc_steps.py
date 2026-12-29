#!/usr/bin/env python3
"""Script steps of the cc- agents (#460).

Usage:
  cc_steps.py collect --repo DIR --base REF --profile FILE --out DIR [--head REF]
                      [--skip-measure]
  cc_steps.py step {scope,rules,gather,relate,measure,split} RUN_DIR
  cc_steps.py judge RUN_DIR --client claude --model ID --budget USD [--show]
  cc_steps.py judge RUN_DIR --client codex --model ID --max-tokens N [--show]
  cc_steps.py finish RUN_DIR

"collect" runs all steps into a new folder. "step" repeats one of them from the
files in that folder. No step changes the project, and only "judge" calls an AI. All text
comes from git objects, so untracked files are never read. The one exception is
the project's conf file. Only "measure" runs project code: lint and tests, in
throwaway copies.

The run folder holds copies of the code: keep it outside the project.
Formats: docs/architecture/cc-agents-step-contracts.md

"judge" COSTS TOKENS: it sends the packages to the AI client. With --show it only
prints the command. The client gets no access to the project, and an answer for
which it used a tool is refused. "codex" works only when CC_REVIEW_CLIENTS in the
project's cognitive-core.conf names it; no client ever replaces another one.
"finish" checks the answers of the AI in the run folder and prints the report.

Exit codes: 0 done (also with gaps, see "status"), 1 a step failed, 2 usage,
3 "finish" has no result (see the report).
"""
from __future__ import annotations

import argparse
import shlex
import sys
from pathlib import Path
from typing import Callable, Dict, Tuple

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))  # python3 -I leaves the own folder out

# pylint: disable=wrong-import-position
from cc_base import Json, Run, StepError, start  # noqa: E402
from cc_collect import gather, relate, rules, scope, show_path, split  # noqa: E402
from cc_judge import CLIENTS, Request, check_client, judge, prompt_for, schema  # noqa: E402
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


def skip_measure(run: Run) -> None:
    run.save("measure", {"step": "MEASURE", "format": 1, "status": "NOT_RUN", "reason": "lint and tests not run",
                         "results": [{"id": "X1", "tool": "lint and tests", "status": "NOT_RUN", "exit": None,
                                      "output": "", "reason": "switched off for this run"}]})


def collect(args: argparse.Namespace) -> None:
    run = start(args.repo, args.base, args.head, args.profile, args.out)
    if not run_step(run, "scope")["targets"]:
        print("nothing to review")
        return
    fill(run, args.skip_measure)


def fill(run: Run, without_tools: bool) -> None:
    """All steps between SCOPE and JUDGE, with a word on every gap."""
    for name in ("rules", "gather", "relate"):
        run_step(run, name)
    if without_tools:
        skip_measure(run)
    else:
        run_step(run, "measure")
    result = run_step(run, "split")
    for package in result["packages"]:
        print(f"{package['id']}: {package['bytes']} bytes")
    if len(result["packages"]) > 1:
        print(f"P{len(result['packages']) + 1}: compares the packages, made from their answers")
    for name in ("scope", "rules", "material", "related", "measure"):
        data = run.read(name)
        if data["status"] != "OK":
            print(f"{data['step']}: {data['status']}, {show_path(data['reason'])}")
    files = [t["path"] for t in result["too_large"]]
    links = [x for x in result["left_out"] if x not in files]
    if links:
        print(f"left out for size: {', '.join(links)}")
    if files:
        print(f"WARNING: the AI will not see these files, they are too large for a package: {', '.join(files)}")


def ask_ai(args: argparse.Namespace) -> None:
    run = Run(args.run)
    in_tokens = CLIENTS[args.client].unit == "tokens"
    budget, other = (args.max_tokens, args.budget) if in_tokens else (args.budget, args.max_tokens)
    if budget is None or other is not None:
        raise StepError(f"client '{args.client}' needs {'--max-tokens' if in_tokens else '--budget'} as its only limit")
    check_client(run, args.client)
    for note in CLIENTS[args.client].notes():
        print(f"note: {note}")
    if args.show:
        questions = [q["id"] for q in run.settings["questions"]]
        command = CLIENTS[args.client].command(Request("", schema(questions), args.model, budget, 0))
        print(shlex.join(command))
        for path in sorted(run.folder.glob("package-P*.json")):
            print(f"{path.stem}: {len(prompt_for(run.read(path.stem), questions).encode('utf-8', 'replace'))} bytes on stdin")
        return
    result = judge(run, args.client, args.model, budget)
    total = result["total"]
    print(f"JUDGE: {result['status']}, {len(result['calls'])} calls, {total['seconds']} s, "
          f"{sum(total[k] for k in ('input', 'output', 'cache_read', 'cache_creation'))} tokens, "
          + ("price not reported" if total["cost_usd"] is None else f"{total['cost_usd']:.4f} USD"))
    if result["status"] != "OK":
        print(show_path(result["reason"]))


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
    ask = commands.add_parser("judge", help="ask the AI (costs tokens)")
    ask.add_argument("run", type=Path)
    ask.add_argument("--client", choices=list(CLIENTS), required=True)
    ask.add_argument("--model", required=True, help="full model id")
    ask.add_argument("--budget", type=float, help="claude: emergency stop in USD for the whole run")
    ask.add_argument("--max-tokens", type=int, help="codex: emergency stop in tokens for the whole run")
    ask.add_argument("--show", action="store_true", help="print the command and call nothing")
    last = commands.add_parser("finish", help="check the answers and write the report")
    last.add_argument("run", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "collect":
            collect(args)
        elif args.command == "judge":
            ask_ai(args)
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
