"""Step MEASURE: run lint and the tests that belong to the change (#460).

This step runs code of the project, like a developer would. Every test gets its
own throwaway copy and temporary folder. The project itself is never changed.
A check that did not run, or only a weaker one, is said and never looks clean.
"""
from __future__ import annotations

import os
import re
import shlex
import shutil
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Dict, List, NamedTuple, Optional, Set

from cc_base import Json, Run, StepError, is_test, kind_of, read_blobs, read_tree
from cc_collect import Relations
from cc_commands import MARKS, Check, Choice, by_folder, choose_commands, nearest, pick
from cc_copies import Copies, Done

LINT_SECONDS = 60
# A lint command that names one of these but does not find it checks less than it should
LINTERS = {"shellcheck": "shell", "ruff": "python", "flake8": "python", "pylint": "python", "eslint": "js",
           "perlcritic": "perl", "golangci-lint": "go", "checkstyle": "java"}
FAILURE = re.compile(r"(?i)\b(fail(ed|ure|ures)?|errors?|not ok|traceback|panic|expected|unbound variable|not found)\b")
PASSED = re.compile(r"\bPASS(ED)?\b|\b0 (failed|failures|errors)\b")
# What test tools print when no test ran, and when at least one did
NO_TEST = re.compile(r"(?i)\bno tests? (ran|run|found|files?|were found|to run|is available)|Tests run: 0,|\b0 passing|"
                     r"NO-SOURCE|NOTESTS|running 0 tests|Executed 0 of 0|\b0 tests\b")
ANY_TEST = re.compile(r"(?m)\b[1-9]\d* (?:tests?|examples?|specs?|passed|passing|failed|failing)\b|Tests(?: run:|=)\s*[1-9]|"
                      r"\b(?:Passed|Failed):\s*[1-9]|Executed [1-9]|^ok\b(?!.*no tests)|^\s*(?:--- )?(?:FAIL|not ok)\b|"
                      r"^> Task \S*\btest(?: FAILED)?$|^# (?:pass|fail) [1-9]")
# A failure anywhere in the command counts, not only one at its end
SHELL = ["bash", "-e", "-o", "pipefail", "-c"]
NO_TIME = "no time left"
PACKAGE_FILES = ("package.json", "package-lock.json", "pnpm-lock.yaml", "yarn.lock", "pyproject.toml", "poetry.lock", "uv.lock")


def not_run(tool: str, reason: str) -> Json:
    return {"tool": tool, "status": "NOT_RUN", "exit": None, "output": "", "reason": reason}


def argument(path: str, folder: str) -> str:
    """A path as an argument: seen from the folder, and never taken for an option."""
    path = os.path.relpath(path, folder) if folder else path
    return "./" + path if path.startswith("-") else path


def named_tool(word: str, command: str, folder: str) -> str:
    return f"{word} ({command})" + (f" in {folder}" if folder else "")


def same(line: str) -> str:
    """A line without its numbers: they change with every edit."""
    return re.sub(r"\d+", "0", line.strip())


def failures(output: str) -> List[str]:
    """The lines about failures, each with the one after it."""
    lines = [x for x in output.split("\n") if x.strip()]
    picked: Set[int] = set()
    for number, line in enumerate(lines):
        if FAILURE.search(line) and not PASSED.search(line):
            picked |= {number, number + 1}
    return [lines[n] for n in sorted(picked) if n < len(lines) and not re.search(r"\bPASS(ED)?\b", lines[n])]


def shorten(lines: List[str], limit: int) -> str:
    kept: List[str] = []
    for line in lines:
        limit -= len(line.encode("utf-8", "replace")) + 1
        if limit < 0:
            kept.append(f"[{len(lines) - len(kept)} more lines left out]")
            break
        kept.append(line)
    return "\n".join(kept)


# ---- Lint ----

def lint(check: Check, copies: Copies, limits: Json, python_changed: bool) -> Json:
    """Run the lint command of one check on its files."""
    command, folder = check.lint or "", check.folder
    result = not_run(named_tool("lint", command, folder), "no changed file has a type that the lint command checks")
    if not check.files:
        return result
    copy = copies.look(folder)
    ready, reason = pick(command, copies, copy, folder, python_changed)
    if ready is None:
        return {**result, "reason": f"{reason}: {', '.join(t['path'] for t in check.files)}"}
    result["tool"] = named_tool("lint", ready, folder)
    named = ready + "".join((copy / folder / w).read_text(encoding="utf-8", errors="replace")
                            for w in ready.split() if (copy / folder / w).is_file() and (copy / folder / w).suffix == ".sh")
    kinds = {kind_of(t["path"]) for t in check.files}
    path = copies.environment(copy).get("PATH")
    missing = [n for n, kind in LINTERS.items() if kind in kinds and re.search(rf"\b{n}\b", named)
               and not re.search(rf"\bnpx\b.*\b{n}\b|\b{n}:", named) and not shutil.which(n, path=path)]
    old_copy: Optional[Path] = None
    lines: List[str] = []
    seen_before: List[str] = []
    code, silent, stopped = 0, [], []
    deadline = time.monotonic() + LINT_SECONDS
    for target in check.files if "$1" in ready else check.files[:1]:
        done = copies.execute([*SHELL, ready, "lint", argument(target["path"], folder)], copy, folder,
                              max(1, deadline - time.monotonic()))
        if done.exit is None or done.exit in (126, 127):
            stopped.append(target["path"])
            continue
        code = max(code, abs(done.exit))
        found = [x for x in done.output.split("\n") if x.strip()]
        if done.exit and not found:
            silent.append(target["path"])
        if found and target["old_blob"]:
            old_copy = old_copy or copies.new("base", folder)
            if (old_copy / folder).is_dir():
                before = copies.execute([*SHELL, ready, "lint", argument(target.get("old_path", target["path"]), folder)],
                                        old_copy, folder, max(1, deadline - time.monotonic()))
                old = {same(x) for x in before.output.split("\n")}
                seen_before += [x for x in found if same(x) in old]
                found = [x for x in found if same(x) not in old]
        lines += found
    notes = []
    if missing:
        notes.append(f"{', '.join(missing)} not installed, only a weaker check ran")
    if stopped:
        notes.append(f"did not run for {', '.join(stopped)}")
    if silent:
        notes.append(f"failed without any message for {', '.join(silent)}")
    if re.match(r"(bash|sh|zsh) -n\b", ready):
        notes.append("this command checks only the syntax")
    if "||" in ready:
        notes.append("the command can hide a failure")
    if seen_before:
        notes.append(f"{len(seen_before)} lines left out that are also on main")
    if not lines and not silent and len(stopped) < len(check.files):
        if code:  # also a tool that cannot even start fails like this on both sides
            notes.insert(0, f"failed with exit {code}, but every line is also on main; the first ones are shown")
            lines = seen_before[:3]
        else:
            notes.insert(0, "nothing new found")
    status = "NOT_RUN" if len(stopped) == len(check.files) or stopped and "$1" not in ready \
        else "PARTIAL" if missing or stopped or silent or "||" in ready else "OK"
    result.update(status=status, exit=None if status == "NOT_RUN" else code, output=shorten(lines, limits["tool_output_bytes"]))
    result.pop("reason")
    return {**result, "reason": "; ".join(notes)} if notes else result


# ---- Tests ----

class Plan(NamedTuple):
    prefix: List[str]      # command before the test file, or the complete command
    candidates: List[str]  # test files it can run; empty: only all tests at once


def plan(command: str, tree: Dict[str, Any], texts: Dict[str, str]) -> Plan:
    """How to run a single test file. Never runs a file that the project's own command would not run.

    The paths are seen from the folder where the command runs."""
    try:
        words = shlex.split(command)
    except ValueError:
        return Plan([*SHELL, command], [])
    everything = Plan([*SHELL, command], [])
    if any(re.search(r"[;&|<>$`]", w) for w in words):
        return everything
    for number, word in enumerate(words):
        tool = word.rsplit("/", 1)[-1]
        if tool in ("pytest", "jest", "vitest", "prove"):
            keep = words[:number + 1] + (["run"] if tool == "vitest" else ["-l"] if tool == "prove" else [])
            pattern = {"pytest": r"(^|/)(test_[^/]*|[^/]*_test)\.py$", "prove": r"\.t$"}.get(
                tool, r"(\.(test|spec)\.|/__tests__/.*\.)[cm]?[jt]sx?$")
            return Plan(keep, sorted(p for p in tree if re.search(pattern, p)))
        script = word[2:] if word.startswith("./") else word
        if script in texts and kind_of(script, texts[script]) == "shell":
            # A runner script: its loop over <folder>/*.sh names the folder with the tests
            base = script.rpartition("/")[0]
            found = set()
            for folder in re.findall(r"([\w.-]+)/[\"']?\*", texts[script]):
                parent = f"{base}/{folder}" if base else folder
                found |= {p for p in tree if p.rpartition("/")[0] == parent and p.endswith((".sh", ".bash"))}
            return Plan(["bash"], sorted(found - {script})) if found else everything
    return everything


def choose(run: Run, candidates: List[str]) -> List[str]:
    """Tests that belong to the change, the closest first."""
    relations = Relations(run)
    score: Dict[str, int] = {}
    every = set(candidates)

    def add(path: str, points: int) -> None:
        if path in every:
            score[path] = score.get(path, 0) + points

    for target in relations.targets:
        if target["new_blob"]:
            add(target["path"], 100)
    for target in relations.active:
        path = target["path"]
        if path in every or is_test(path):
            continue
        for name in {p for source, _ in relations.mentions(path) for p in [source.path, *source.copies]}:
            add(name, 3)
        folder, _, name = path.rpartition("/")
        for word, points in ((folder.rpartition("/")[2], 2), (Path(name).stem, 1)):
            if len(word) >= 4:
                for test in every:
                    if re.search(rf"(?<![A-Za-z]){re.escape(word)}(?![A-Za-z])", test.rpartition("/")[2]):
                        add(test, points)
    return sorted(score, key=lambda p: (-score[p], p))


def ran_tests(done: Done) -> Optional[bool]:
    """Did at least one test run? None: the output does not say it."""
    if ANY_TEST.search(done.output):
        return True
    return False if NO_TEST.search(done.output) else None


def one_test(copies: Copies, command: List[str], name: str, folder: str, on_base: bool, single: bool, deadline: float,
             limits: Json) -> Json:
    """Run a test. After a failure: is it also there on main, and does it stay?"""
    result = not_run(name if name.startswith("all") else f"test {name}", "")
    result.pop("reason")

    def go(side: str) -> Optional[Done]:
        copy = copies.new(side, folder)
        try:
            left = min(limits["test_seconds"], deadline - time.monotonic())
            return copies.execute(command, copy, folder, left) if left >= 2 and (copy / folder).is_dir() else None
        finally:
            shutil.rmtree(copy.parent, ignore_errors=True)

    first = go("head") if deadline - time.monotonic() >= 2 else None
    if first is None:
        return {**result, "reason": NO_TIME}
    result["seconds"] = first.seconds
    if first.exit is None:
        return {**result, "reason": f"stopped after {first.seconds} seconds"}
    lines = [x for x in first.output.split("\n") if x.strip()]
    if first.exit in (126, 127):
        return {**result, "reason": "command not found", "output": shorten(lines[-3:], 500)}
    ran = True if command[0] == "bash" and single else ran_tests(first)  # a script of the project says it as it likes
    if ran is False:
        return {**result, "reason": f"no test was executed (exit {first.exit})", "output": shorten(lines[-3:], 500)}
    result.update(status="OK", exit=first.exit)
    if first.exit == 0:
        if ran is None:
            result.update(status="PARTIAL", reason="passed, but the output does not say that any test ran")
        return {**result, "output": shorten(lines[-1:], 300)}
    shown = failures(first.output) or lines[-20:]
    before = go("base") if on_base else None
    if not on_base:
        note = "new test, not on main"
    elif before is None or before.exit is None:
        note = "failed; not compared with main, no time left"
    elif before.exit == 0:
        again = go("head")
        if again is not None and again.exit == 0:
            note = "UNSTEADY: failed once, passed when repeated"
        else:
            note = "NEW failure: passes on main" + ("" if again else ", not repeated")
    else:
        old = {same(x) for x in before.output.split("\n")}
        shown = [x for x in shown if same(x) not in old]
        note = "fails on main too" + (", but these lines are new" if shown else ", with the same lines")
    return {**result, "reason": note, "output": shorten(shown + [x for x in lines[-1:] if x not in shown], limits["tool_output_bytes"])}


def tests(check: Check, run: Run, copies: Copies, deadline: float, python_changed: bool) -> List[Json]:
    """Run the tests of one check that belong to the change."""
    limits, folder, prefix = run.limits, check.folder, check.folder + "/" if check.folder else ""
    command, reason = pick(check.test or "", copies, copies.look(folder), folder, python_changed)
    if command is None:
        return [not_run(named_tool("tests", check.test or "", folder), reason)]
    tree = read_tree(run.repo, run.settings["head"])
    old_tree = read_tree(run.repo, run.settings["base"])
    own = {p[len(prefix):]: e for p, e in tree.items() if p.startswith(prefix)}
    if check.pack in ("node", "react"):  # a package below has its own command
        names, mark = by_folder(tree), f"{prefix}package.json"
        own = {p: e for p, e in own.items() if nearest(prefix + p, MARKS["js"], names) == mark}
    named = [p for w in command.split() for p in [w[2:] if w.startswith("./") else w] if p in own]
    blobs = read_blobs(run.repo, [own[p].blob for p in named])
    how = plan(command, own, {p: blobs[own[p].blob] or "" for p in named})
    if not how.candidates:
        return [one_test(copies, how.prefix, named_tool("all", command, folder), folder, True, False, deadline, limits)]
    candidates = [prefix + p for p in how.candidates]
    chosen = choose(run, candidates)
    workers = max(1, min(limits["tests_parallel"], (os.cpu_count() or 2) - 1))
    with ThreadPoolExecutor(workers) as pool:
        try:
            results = list(pool.map(lambda p: one_test(copies, [*how.prefix, argument(p, folder)], p, folder, p in old_tree,
                                                       True, deadline, limits), chosen))
        except BaseException:  # the review is ended: the pool waits for its tests, so end them first
            copies.stop()
            raise
    others = len(candidates) - len(chosen)
    reasons = []
    late = [r["tool"][5:] for r in results if r.get("reason") == NO_TIME]
    if late:  # one line for all of them
        results = [r for r in results if r.get("reason") != NO_TIME]
        reasons.append(f"linked to the change, but no time left: {', '.join(late)}")
    if others:
        reasons.append(f"{others} without a visible link to the change")
    if reasons:
        results.append(not_run("other tests" + (f" in {folder}" if folder else ""), "; ".join(reasons)))
    return results


# ---- All together ----

def with_reason(files: Dict[str, str]) -> str:
    """The files, grouped by the reason why nothing checks them."""
    groups: Dict[str, List[str]] = {}
    for path, reason in files.items():
        groups.setdefault(reason, []).append(path)
    return "; ".join(f"{', '.join(paths)}: {reason}" for reason, paths in groups.items())


def lint_all(choice: Choice, copies: Copies, limits: Json, python_changed: bool) -> List[Json]:
    results = []
    if "lint" in choice.errors:
        results.append(not_run("lint", choice.errors["lint"]))
    results += [lint(c, copies, limits, python_changed) for c in choice.checks if c.lint and (c.files or not c.pack)]
    if choice.no_code:
        text = "not checked, other file type: " + ", ".join(choice.no_code)
        if results and results[0]["status"] != "NOT_RUN":
            results[0]["reason"] = "; ".join(x for x in (results[0].get("reason"), text) if x)
    if choice.no_lint:
        results.append(not_run("lint of other files" if results else "lint",
                               "no lint command is configured. " + with_reason(choice.no_lint)))
    return results or [not_run("lint", "no lint command is configured")]


def test_all(choice: Choice, run: Run, copies: Copies, python_changed: bool) -> List[Json]:
    results = []
    if "test" in choice.errors:
        results.append(not_run("tests", choice.errors["test"]))
    deadline = time.monotonic() + run.limits["measure_seconds"]
    for check in choice.checks:
        if check.test:
            results += tests(check, run, copies, deadline, python_changed)
    if choice.no_test:
        results.append(not_run("tests of other files" if results else "tests",
                               "no test command is configured. " + with_reason(choice.no_test)))
    return results or [not_run("tests", "no test command is configured")]


def measure(run: Run) -> Json:
    """What do the tools say?"""
    with tempfile.TemporaryDirectory(prefix="cc-measure.") as folder:
        try:
            targets = [t for t in run.read("scope")["targets"] if not t.get("same_as") and not t.get("special")]
            tree = read_tree(run.repo, run.settings["head"])
            choice = choose_commands(run.settings, targets, tree,
                                     lambda p: read_blobs(run.repo, [tree[p].blob])[tree[p].blob] or "")
            copies = Copies(run, Path(folder).resolve())
            python_changed = any(kind_of(t["path"]) == "python" for t in targets)
            results = lint_all(choice, copies, run.limits, python_changed)
            results += test_all(choice, run, copies, python_changed)
            notes = list(copies.problems)
            stale = [t["path"] for t in targets if t["path"].rpartition("/")[2] in PACKAGE_FILES]
            if stale and copies.packages:
                notes.append(f"{', '.join(stale)} changed, the installed packages can be older")
            if notes:
                results.append(not_run("installed packages", "; ".join(notes)))
        except (StepError, OSError) as error:
            results = [not_run("lint and tests", str(error))]
    gaps = [f"{r['tool']}: {r['reason']}" for r in results if r["status"] != "OK"]
    return run.write("measure", "MEASURE", gaps, results=[{"id": f"X{n}", **r} for n, r in enumerate(results, 1)])
