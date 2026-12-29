#!/usr/bin/env python3
"""The command of the skill /cc-review: review the current branch before the merge (#465).

Usage: cc_review.py [--base REF] [--model ID] [--budget USD] [--package-kb N]
                    [--run-tools] [--keep DIR] [--show]

COSTS TOKENS: one call of the client "claude" per package, usually one, and one more that
compares them when there are several. --show stops
before the call. Nothing in the project changes, and nothing is written to GitHub:
the command to record the result is printed for the user.

Settings come from cognitive-core.conf in the base commit, see conf_source() in cc_base.py.

Exit codes: 0 the review is complete, whatever it found; 1 no result; 2 refused before
any AI call. No other reviewer is ever started.
"""
from __future__ import annotations

import argparse
import os
import re
import shlex
import shutil
import signal
import sys
import tempfile
from pathlib import Path
from typing import List, NamedTuple, Optional, Tuple

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))  # python3 -I leaves the own folder out

# pylint: disable=wrong-import-position
from cc_base import CONF_FILES, Json, Run, StepError, conf_value, decode_path, git, setting, start  # noqa: E402
from cc_collect import show_path  # noqa: E402
from cc_judge import CLIENTS, MAX_USD, ZWSP, check_client, judge  # noqa: E402
from cc_steps import fill, run_step  # noqa: E402
from cc_verify import finish, too_long_lines, undecided_tests  # noqa: E402

CLIENT = "claude"
MODEL = "claude-sonnet-5-6"   # the one that was compared and repeated, see docs/architecture/cc-reviewer-concept.md
BUDGET = "2"
PROFILE = Path(__file__).resolve().parent / "profiles" / "cc-reviewer.json"
SKILLS = Path(__file__).resolve().parents[2]
# A change to these files changes the review itself
OWN = re.compile(r"(^|/)cognitive-core\.conf$|(^|/)skills/(cc-review|project-board)/")
PACKAGE_KB = (40, 150)        # rules and questions alone can take 20
MAX_COMMENT = 60_000          # GitHub takes 65536 characters


class Options(NamedTuple):
    model: str
    budget: float
    run_tools: bool
    package_kb: Optional[int]  # None: the profile decides


# ---- What is reviewed ----

def base_name(repo: Path) -> Optional[str]:
    """The main branch as the conf in the folder names it. main_branch() compares it with the base commit."""
    for name in CONF_FILES:
        if (repo / name).is_file():
            return setting(repo / name, "CC_BRANCH_BASE") or setting(repo / name, "CC_MAIN_BRANCH")
    return None


def main_branch(settings: Json) -> str:
    return conf_value(settings, "CC_BRANCH_BASE") or conf_value(settings, "CC_MAIN_BRANCH") or "main"


def find_base(repo: Path, name: str, any_ref: bool) -> str:
    """The remote branch before the local one, which may be old. Nothing is fetched."""
    for ref in [f"refs/remotes/origin/{name}", f"refs/heads/{name}"] + ([name] if any_ref else []):
        try:
            git(repo, "rev-parse", "--verify", "--quiet", "--end-of-options", ref + "^{commit}")
            return ref
        except StepError:
            continue
    raise StepError(f"there is no branch '{name}': name the base with --base")


def uncommitted(repo: Path) -> List[str]:
    """Changed and new files that are in no commit. Ignored files are left out."""
    items = git(repo, "status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames").split(b"\0")
    return [decode_path(item[3:]) for item in items if item]


def options(settings: Json, args: argparse.Namespace) -> Options:
    """An option of the command line counts before the setting."""
    model = args.model or conf_value(settings, "CC_REVIEW_MODEL") or MODEL
    if not CLIENTS[CLIENT].model.fullmatch(model):
        raise StepError(f"CC_REVIEW_MODEL: '{model}' is not a full model id")
    text = args.budget or conf_value(settings, "CC_REVIEW_BUDGET") or BUDGET
    budget = float(text) if re.fullmatch(r"\d{1,6}(\.\d{1,4})?", text) else 0.0
    if not 0 < budget <= MAX_USD:
        raise StepError(f"CC_REVIEW_BUDGET: '{text}' is not a number above 0 and at most {MAX_USD}")
    tools = conf_value(settings, "CC_REVIEW_RUN_TOOLS") or "false"
    if tools not in ("true", "false"):
        raise StepError(f"CC_REVIEW_RUN_TOOLS: '{tools}' is not supported, use true or false")
    size = args.package_kb or conf_value(settings, "CC_REVIEW_PACKAGE_KB") or ""
    if size and not (re.fullmatch(r"[1-9]\d{1,2}", size) and PACKAGE_KB[0] <= int(size) <= PACKAGE_KB[1]):
        raise StepError(f"CC_REVIEW_PACKAGE_KB: '{size}' is not a whole number from {PACKAGE_KB[0]} to {PACKAGE_KB[1]}")
    return Options(model, budget, args.run_tools or tools == "true", int(size) if size else None)


def advice(too_large: List[Json], limit: int) -> str:
    """What helps when files fit into no package."""
    needed = max(-(-t["needs"] // 1000) for t in too_large)
    if needed <= PACKAGE_KB[1]:
        return f"The review cannot be complete. {needed} KB are enough: --package-kb {needed}, or CC_REVIEW_PACKAGE_KB (now {limit // 1000})"
    return f"The review cannot be complete. {needed} KB would be needed, at most {PACKAGE_KB[1]} are possible: a person has to read them"


# ---- What the result means for the merge ----

def decide(run: Run, report: Json, own: List[str]) -> Tuple[Optional[str], List[str]]:
    """PASS, FAIL, or None with the reasons why a person has to decide."""
    if report["verdict"] == "changes_needed":
        return "FAIL", []
    verified, gathered = run.read("verified"), run.read("material")
    reasons = [f"not shown to the AI: {show_path(w['path'])} ({w['reason']})" for w in gathered["withheld"]]
    reasons += too_long_lines(gathered) + undecided_tests(run.read("measure"))
    if verified["not_joined"]:
        reasons.append(f"the packages were not compared with each other: {verified['not_joined']}")
    reasons += dict.fromkeys(f"question {q['question']} has no answer" for q in verified["open_questions"])
    errors = sum(f["severity"] == "error" for f in verified["unconfirmed"])
    if errors:
        reasons.append(f"{errors} error(s) that a script could not confirm")
    reasons += [f"the review depends on this file, and it is changed: {show_path(path)}" for path in own]
    reasons += [f"the change edits rules it is judged by: {show_path(path)}" for path in changed_rules(run)]
    return (None, reasons) if reasons else ("PASS", [])


# ---- The text for the PR, which may be public ----

def harmless(text: str, repo: Path) -> str:
    """No local path, no mention, no HTML, no link or picture."""
    for path, name in ((str(repo), "."), (str(Path.home()), "~")):
        if len(path) > 1:
            text = re.sub(re.escape(path) + r"(?![\w-])", name, text)
    text = re.sub(r"/(?:home|Users)/[^/\s\"'`:]+", "~", text)
    text = re.sub(r"(?:/private)?/(?:tmp|var/folders|var/tmp)/[^\s\"'`)\]]+", "[temporary path]", text)
    text = re.sub(r"\b(https?|ftp)://", lambda m: m.group(1) + ":" + ZWSP + "//", text)
    return re.sub(r"([@<]|\](?=[(\[:]))", lambda m: m.group(1) + ZWSP, text)


def comment(run: Run, report: Json, result: Optional[str], reasons: List[str], tools: bool, base: str) -> str:
    """The report without the output of tools and without names of withheld files."""
    settings = run.settings
    rules = {r["id"]: r for r in run.read("rules")["rules"]}
    hidden = [w["path"] for w in run.read("material")["withheld"]]
    withheld = len(hidden)
    out = [f"**cc-reviewer: {result or 'no decision, a person has to look'}**\n\n",
           f"Commit {settings['head']}, compared with {base} ({settings['base'][:12]}).\n"]
    if not tools:
        out.append("Lint and tests did not run in this review.\n")
    if withheld:
        out.append(f"{withheld} changed file(s) were not shown to the AI.\n")
    others = len(reasons) - withheld
    if others > 0:
        out.append(f"{others} more reason(s) why a person has to decide are in the local report.\n")
    changed = changed_rules(run)
    if changed:
        out.append(f"The change edits rules it is judged by: {', '.join(show_path(p) for p in changed)}.\n")
    out.append("\n" + ", ".join(f"{n} {s}" for s, n in report["counts"].items()) + "\n")
    parts = [("Findings", [f for f in report["findings"] if f["severity"] != "positive"]),
             ("Not confirmed by a script", report["unconfirmed"]),
             ("Done well", [f for f in report["findings"] if f["severity"] == "positive"])]
    for title, findings in parts:
        if findings:
            out.append(f"\n### {title}\n\n")
        for finding in findings:
            place = (finding.get("path") or "whole change") + (f":{finding['line']}" if finding.get("line") else "")
            line = " ".join(finding["problem"].split())
            out.append(f"- **{finding['severity']}** `{place}` {line}\n")
            if finding.get("fix"):
                out.append(f"  Fix: {' '.join(finding['fix'].split())}\n")
            if finding.get("rule") in rules:
                source = rules[finding["rule"]]["source"]
                out.append(f"  Rule: {show_path(source['path'])}:{source['line']}\n")
    failed = [t["tool"] for t in report["tools"]]
    if failed:
        out.append(f"\n{len(failed)} tool(s) reported something, see the local report.\n")
    out.append("\n" + "; ".join(", ".join(str(v) for v in j.values()) for j in report["judged_by"]) + "\n")
    text = "".join(out)
    for path in sorted(hidden, key=len, reverse=True):
        for name in dict.fromkeys((path, show_path(path), path.rpartition("/")[2])):
            text = re.sub(rf"(?<![\w./-]){re.escape(name)}(?![\w-])", "[a file that was not shown]", text)
    text = harmless(text, run.repo)
    return text if len(text) <= MAX_COMMENT else text[:MAX_COMMENT] + "\n\n[cut, the rest is in the local report]\n"


def changed_paths(run: Run) -> List[str]:
    """Old and new name of every changed file."""
    raw = git(run.repo, "diff", "--name-only", "--no-renames", "-z", "--no-ext-diff", "--no-relative",
              run.settings["base"], run.settings["head"], "--")
    return [decode_path(p) for p in raw.split(b"\0") if p]


def changed_rules(run: Run) -> List[str]:
    """Changed files with rules. A file that is no longer read was removed in one that still is."""
    return sorted(set(run.read("rules")["sources"]) & set(changed_paths(run)))


def record_command(result: str, head: str, body: Path) -> str:
    guard = SKILLS / "project-board" / "pr" / "pr-guard.sh"
    if not guard.is_file():
        return "The skill project-board is not installed, so there is no command to record the result."
    try:  # shorter, and the command must run in the project anyway
        shown = guard.relative_to(Path.cwd().resolve())
    except ValueError:
        shown = guard
    return (f"To record it on the pull request, read {body} first, then:\n"
            f"  bash {shlex.quote(str(shown))} review-record PR_NUMBER --sha {head} --result {result} "
            f"--body-file {shlex.quote(str(body))}")


# ---- The review ----

def review(args: argparse.Namespace, work: Path) -> int:
    repo = Path(decode_path(git(Path("."), "rev-parse", "--show-toplevel")).rstrip("\n")).resolve()
    name = args.base or base_name(repo) or "main"
    ref = find_base(repo, name, bool(args.base))
    keep = args.keep.resolve() if args.keep else None
    if keep and repo in keep.parents:
        raise StepError("--keep needs a folder outside the project")
    run = start(repo, ref, "HEAD", PROFILE, work / "run")
    settings = run.settings
    if not args.base and main_branch(settings) != name:
        raise StepError(f"this branch changes the name of the main branch to '{name}': name the base with --base")
    chosen = options(settings, args)
    if chosen.package_kb:
        settings["limits"]["package_bytes"] = chosen.package_kb * 1000
        run.save("run", settings)
    check_client(run, CLIENT)
    if not args.show and not shutil.which(CLIENT):
        raise StepError(f"client '{CLIENT}' is not installed")
    head, open_files = settings["head"], uncommitted(repo)
    base = re.sub(r"^refs/(remotes|heads)/", "", ref)
    date = git(repo, "log", "-1", "--format=%cs", settings["base"]).decode().strip()
    targets = run_step(run, "scope")["targets"]
    print(f"Reviewing {head[:12]}: {len(targets)} changed file(s) since {base} ({settings['base'][:12]}, {date})")
    print("Settings: " + {"base": f"{settings['conf']['file']} as in {base}", "folder": f"{settings['conf']['file']} (not in git)",
                          "defaults": f"defaults, {base} has no cognitive-core.conf"}[settings["conf"]["from"]]
          + f"; model {chosen.model}, at most {chosen.budget:g} USD, "
          f"packages up to {run.limits['package_bytes'] // 1000} KB")
    if open_files:
        more = f" and {len(open_files) - 20} more" if len(open_files) > 20 else ""
        print(f"NOT reviewed, because not committed: {', '.join(show_path(p) for p in open_files[:20])}{more}")
    if not targets:
        raise StepError("nothing to review")
    print("Lint and tests: " + ("run in copies of the project" if chosen.run_tools else "not run"), flush=True)
    fill(run, not chosen.run_tools)
    too_large = run.read("split")["too_large"]
    if too_large:
        print(advice(too_large, run.limits["package_bytes"]))
        print("The AI calls still cost tokens: they give findings for the other files, but no result for the merge.")
    if args.show:
        if keep:
            shutil.copytree(run.folder, keep)
        print("--show: no AI was called")
        return 0
    sys.stdout.flush()
    try:
        judged = judge(run, CLIENT, chosen.model, chosen.budget)
        report = finish(run)
    except (StepError, OSError, ValueError) as error:
        print(f"cc-review: no result: {error}", file=sys.stderr)
        return 1
    finally:
        if keep:
            shutil.copytree(run.folder, keep)
    total = judged["total"]
    print(f"AI: {len(judged['calls'])} call(s), {total['seconds']} s, "
          f"{sum(total[k] for k in ('input', 'output', 'cache_read', 'cache_creation'))} tokens, {total['cost_usd']:.4f} USD\n")
    text = (run.folder / "report.md").read_text(encoding="utf-8")
    print(text)
    if report["verdict"] == "no_result":
        print("NO RESULT: nothing to record. No other reviewer was started.")
        return 1
    result, reasons = decide(run, report, [p for p in dict.fromkeys(changed_paths(run) + open_files) if OWN.search(p)])
    folder = Path(tempfile.mkdtemp(prefix="cc-review-result."))  # stays, it holds no code
    (folder / "report.md").write_text(text, encoding="utf-8")
    body = folder / "comment.md"
    body.write_text(comment(run, report, result, reasons, chosen.run_tools, base), encoding="utf-8", errors="backslashreplace")
    if result:
        print(f"Result for the merge: {result}. It is advice, a person decides.\n{record_command(result, head, body)}")
    else:
        print("Result for the merge: none, a person has to decide:")
        print("".join(f"- {r}\n" for r in reasons) + f"Short text for the pull request: {body}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(prog="cc-review.sh", description="Review the current branch (costs tokens)")
    parser.add_argument("--base", help="branch or commit to compare with; default: the main branch in cognitive-core.conf")
    parser.add_argument("--model", help=f"full model id, default {MODEL}")
    parser.add_argument("--budget", help=f"limit in USD for the whole review, default {BUDGET}")
    parser.add_argument("--package-kb", help=f"size limit of a package, {PACKAGE_KB[0]} to {PACKAGE_KB[1]}, default 80")
    parser.add_argument("--run-tools", action="store_true", help="run lint and tests of the branch, with your rights")
    parser.add_argument("--keep", type=Path, help="keep the working files, which contain code, in this new folder")
    parser.add_argument("--show", action="store_true", help="collect the material and call no AI")
    args = parser.parse_args()
    for number in (signal.SIGTERM, signal.SIGHUP):  # so that the client and the copies are removed
        signal.signal(number, lambda n, _: sys.exit(128 + n))
    if args.keep and (os.path.lexists(args.keep) or not args.keep.parent.is_dir()):
        print(f"cc-review: --keep needs a new folder: {args.keep}", file=sys.stderr)
        return 2
    try:
        with tempfile.TemporaryDirectory(prefix="cc-review.") as work:
            return review(args, Path(work))
    except (StepError, OSError, ValueError) as error:
        print(f"cc-review: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
