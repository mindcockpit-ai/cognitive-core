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
import signal
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Dict, List, NamedTuple, Optional, Set, Tuple

from cc_base import (PRIVATE_KEY, SECRET_WORD, Json, Run, StepError, conf_value, git, hide_secrets, is_test, kind_of,
                     read_blobs, read_tree)
from cc_collect import Relations

LINT_SECONDS = 60
# A lint command that names one of these but does not find it checks less than it should
LINTERS = {"shellcheck": "shell", "ruff": "python", "flake8": "python", "pylint": "python", "eslint": "code",
           "perlcritic": "code", "golangci-lint": "code", "checkstyle": "code"}
PRIVATE_ENV = re.compile(rf"(?i){SECRET_WORD}|_KEY$|_AUTH|^(GH|GITHUB|GIT|ANTHROPIC|CLAUDE|OPENAI|CODEX)_")
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
FAILURE = re.compile(r"(?i)\b(fail(ed|ure|ures)?|errors?|not ok|traceback|panic|expected|unbound variable|not found)\b")
PASSED = re.compile(r"\bPASS(ED)?\b|\b0 (failed|failures|errors)\b")


class Done(NamedTuple):
    exit: Optional[int]  # None: stopped by the time limit
    output: str
    seconds: int


class Copies:
    """Throwaway copies of the project, one per use."""

    def __init__(self, run: Run, work: Path) -> None:
        self.run, self.work = run, work

    def new(self, side: str) -> Path:
        copy = Path(tempfile.mkdtemp(prefix=f"{side}-", dir=self.work)) / "project"
        git(self.run.repo, "clone", "-q", "--shared", "--no-checkout", "--template=", str(self.run.repo), str(copy))
        git(copy, "remote", "remove", "origin")
        git(copy, "-c", "core.hooksPath=/dev/null", "-c", "advice.detachedHead=false", "checkout", "-q", "-B", "review",
            self.run.settings[side])
        return copy


def execute(command: List[str], cwd: Path, seconds: float) -> Done:
    """Run one command without input, private variables or survivors."""
    temporary = cwd.parent / "tmp"
    temporary.mkdir(exist_ok=True)
    env = {k: v for k, v in os.environ.items() if not PRIVATE_ENV.search(k)}
    env.update(TMPDIR=str(temporary), TERM="dumb", CI="true", PYTHONDONTWRITEBYTECODE="1")
    begin = time.monotonic()
    log = cwd.parent / "output"
    code: Optional[int]
    with log.open("wb") as sink:
        try:
            process = subprocess.Popen(command, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=sink,
                                       stderr=subprocess.STDOUT, start_new_session=True)
        except OSError as error:
            return Done(127, str(error), 0)
        try:
            code = process.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            code = None
        try:  # the whole group, also what the command left in the background
            os.killpg(process.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        process.wait()
    with log.open("rb") as source:
        size = source.seek(0, os.SEEK_END)
        source.seek(max(0, size - 2_000_000))
        text = source.read().decode("utf-8", "replace")
    text = ANSI.sub("", text).replace("\r", "\n")
    for path, name in ((str(cwd) + "/", ""), (str(cwd), "."), (str(temporary), "$TMPDIR")):
        text = text.replace(path, name)
    text = "[output withheld: contains a private key]" if PRIVATE_KEY.search(text) else hide_secrets(text)[0]
    return Done(code, text.strip("\n"), round(time.monotonic() - begin))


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

def lint(run: Run, copies: Copies) -> Json:
    result: Json = {"tool": "lint", "status": "NOT_RUN", "exit": None, "output": ""}
    command = conf_value(run.repo, "CC_LINT_COMMAND")
    if not command or command.startswith("echo "):
        return {**result, "reason": "no lint command is configured"}
    result["tool"] = f"lint ({command})"
    suffixes = tuple((conf_value(run.repo, "CC_LINT_EXTENSIONS") or "").split())
    targets = [t for t in run.read("scope")["targets"]
               if t["new_blob"] and not t.get("same_as") and not t.get("special")]
    checked = [t for t in targets if not suffixes or t["path"].endswith(suffixes)]
    if not checked:
        return {**result, "reason": "no changed file has a type that the lint command checks"}
    copy = copies.new("head")
    named = command + "".join((copy / w).read_text(encoding="utf-8", errors="replace")
                              for w in command.split() if (copy / w).is_file())
    kinds = {kind_of(t["path"]) for t in checked}
    missing = [n for n, kind in LINTERS.items() if kind in kinds and re.search(rf"\b{n}\b", named) and not shutil.which(n)]
    old_copy: Optional[Path] = None
    lines: List[str] = []
    known, code, stopped = 0, 0, []
    deadline = time.monotonic() + LINT_SECONDS
    for target in checked if "$1" in command else checked[:1]:
        done = execute(["bash", "-c", command, "lint", target["path"]], copy, max(1, deadline - time.monotonic()))
        if done.exit is None or done.exit in (126, 127):
            stopped.append(target["path"])
            continue
        code = max(code, done.exit)
        found = [x for x in done.output.split("\n") if x.strip()]
        if found and target["old_blob"]:
            old_copy = old_copy or copies.new("base")
            before = execute(["bash", "-c", command, "lint", target.get("old_path", target["path"])], old_copy,
                             max(1, deadline - time.monotonic()))
            old = {same(x) for x in before.output.split("\n")}
            known += sum(same(x) in old for x in found)
            found = [x for x in found if same(x) not in old]
        lines += found
    notes = []
    if missing:
        notes.append(f"{', '.join(missing)} not installed, only a weaker check ran")
    if stopped:
        notes.append(f"did not run for {', '.join(stopped)}")
    if re.match(r"(bash|sh|zsh) -n\b", command):
        notes.append("this command checks only the syntax")
    if known:
        notes.append(f"{known} lines left out that are also on main")
    if len(checked) < len(targets):
        notes.append("not checked, other file type: " + ", ".join(t["path"] for t in targets if t not in checked))
    if not lines and len(stopped) < len(checked):
        notes.insert(0, "nothing new found")
    result.update(status="NOT_RUN" if len(stopped) == len(checked) else "PARTIAL" if missing or stopped else "OK",
                  exit=code, output=shorten(lines, run.limits["tool_output_bytes"]))
    return {**result, "reason": "; ".join(notes)} if notes else result


# ---- Tests ----

class Plan(NamedTuple):
    prefix: List[str]      # command before the test file, or the complete command
    candidates: List[str]  # test files it can run; empty: only all tests at once


def plan(command: str, tree: Dict[str, Any], texts: Dict[str, str]) -> Plan:
    """How to run a single test file. Never runs a file that the project's own command would not run."""
    try:
        words = shlex.split(command)
    except ValueError:
        return Plan(["bash", "-c", command], [])
    everything = Plan(["bash", "-c", command], [])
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
        for name in {source.path for source, _ in relations.mentions(path)}:
            add(name, 3)
        folder, _, name = path.rpartition("/")
        for word, points in ((folder.rpartition("/")[2], 2), (Path(name).stem, 1)):
            if len(word) >= 4:
                for test in every:
                    if re.search(rf"(?<![A-Za-z]){re.escape(word)}(?![A-Za-z])", test.rpartition("/")[2]):
                        add(test, points)
    return sorted(score, key=lambda p: (-score[p], p))


def one_test(copies: Copies, command: List[str], path: str, on_base: bool, deadline: float, limits: Json) -> Json:
    """Run a test. After a failure: is it also there on main, and does it stay?"""
    result: Json = {"tool": f"test {path}", "status": "NOT_RUN", "exit": None, "output": ""}

    def go(side: str) -> Optional[Done]:
        left = min(limits["test_seconds"], deadline - time.monotonic())
        if left < 2:
            return None
        copy = copies.new(side)
        try:
            return execute(command, copy, left)
        finally:
            shutil.rmtree(copy.parent, ignore_errors=True)

    first = go("head")
    if first is None:
        return {**result, "reason": "no time left"}
    result["seconds"] = first.seconds
    if first.exit is None:
        return {**result, "reason": f"stopped after {first.seconds} seconds"}
    if first.exit in (126, 127):
        return {**result, "reason": "command not found", "output": shorten(first.output.split("\n")[-3:], 500)}
    lines = [x for x in first.output.split("\n") if x.strip()]
    result.update(status="OK", exit=first.exit)
    if first.exit == 0:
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


def tests(run: Run, copies: Copies) -> Tuple[List[Json], List[str]]:
    limits = run.limits
    command = conf_value(run.repo, "CC_TEST_COMMAND")
    if not command or command.startswith("echo "):
        return [{"tool": "tests", "status": "NOT_RUN", "exit": None, "output": "",
                 "reason": "no test command is configured"}], ["no test command"]
    tree = read_tree(run.repo, run.settings["head"])
    old_tree = read_tree(run.repo, run.settings["base"])
    named = [p for w in command.split() for p in [w[2:] if w.startswith("./") else w] if p in tree]
    blobs = read_blobs(run.repo, [tree[p].blob for p in named])
    how = plan(command, tree, {p: blobs[tree[p].blob] or "" for p in named})
    deadline = time.monotonic() + limits["measure_seconds"]
    if not how.candidates:
        result = one_test(copies, how.prefix, f"all ({command})", True, deadline, limits)
        return [result], [] if result["status"] == "OK" else [f"tests: {result['reason']}"]
    chosen = choose(run, how.candidates)
    todo, rest = chosen[:limits["tests_max"]], chosen[limits["tests_max"]:]
    workers = max(1, min(limits["tests_parallel"], (os.cpu_count() or 2) - 1))
    with ThreadPoolExecutor(workers) as pool:
        results = list(pool.map(
            lambda p: one_test(copies, [*how.prefix, p], p, p in old_tree, deadline, limits), todo))
    gaps = [f"{r['tool']}: {r['reason']}" for r in results if r["status"] != "OK"]
    others = len(how.candidates) - len(chosen)
    reasons = []
    if rest:
        reasons.append(f"matching, but over the limit of {limits['tests_max']}: {', '.join(rest)}")
    if others:
        reasons.append(f"{others} without a visible link to the change")
    if reasons:
        results.append({"tool": "other tests", "status": "NOT_RUN", "exit": None, "output": "",
                        "reason": "; ".join(reasons)})
        gaps.append(f"{len(rest) + others} of {len(how.candidates)} tests not run")
    return results, gaps


def measure(run: Run) -> Json:
    """What do the tools say?"""
    with tempfile.TemporaryDirectory(prefix="cc-measure.") as folder:
        copies = Copies(run, Path(folder).resolve())
        gaps: List[str] = []
        try:
            first = lint(run, copies)
        except StepError as error:
            first = {"tool": "lint", "status": "NOT_RUN", "exit": None, "output": "", "reason": str(error)}
        if first["status"] != "OK":
            gaps.append(f"lint: {first['reason']}")
        try:
            others, more = tests(run, copies)
        except StepError as error:
            others = [{"tool": "tests", "status": "NOT_RUN", "exit": None, "output": "", "reason": str(error)}]
            more = [f"tests: {error}"]
    results = [{"id": f"X{n}", **r} for n, r in enumerate([first, *others], 1)]
    return run.write("measure", "MEASURE", gaps + more, results=results)
