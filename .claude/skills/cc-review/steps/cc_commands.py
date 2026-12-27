"""Which lint and test commands belong to which changed file (#463).

The project's own cognitive-core.conf counts first. For other files the language
pack is chosen by the file type and the nearest project file (package.json,
pom.xml ...). What stays unclear is named, never guessed.
"""
from __future__ import annotations

import fnmatch
import json
import os
import re
import shlex
import shutil
from pathlib import Path
from typing import Callable, Dict, Iterable, List, NamedTuple, Optional, Set, Tuple, Union

from cc_base import Json, StepError, conf_value, is_example, kind_of, setting
from cc_copies import Copies



def packs_folder(steps: Path) -> Optional[Path]:
    """The language packs lie beside core/ of the framework. An installed project has none.

    There the same place would be a folder of the reviewed project, so only core/ counts.
    """
    core = steps.parents[2]
    return core.parent / "language-packs" if core.name == "core" else None


PACKS = packs_folder(Path(__file__).resolve().parent)
# The files that mark a project, the most important ones first
MARKS: Dict[str, List[List[str]]] = {
    "python": [["pyproject.toml", "setup.py", "setup.cfg", "tox.ini", "pytest.ini"]],
    "perl": [["cpanfile", "Makefile.PL", "Build.PL", "dist.ini"]],
    "go": [["go.mod"]], "rust": [["Cargo.toml"]], "csharp": [["*.sln", "*.slnx"], ["*.csproj"]],
    "java": [["pom.xml", "build.gradle", "build.gradle.kts", "build.xml"]], "js": [["package.json"]],
}
MARKS["jsp"] = MARKS["java"]
NEEDS = {"mvn": ["pom.xml"], "mvnw": ["pom.xml"], "ant": ["build.xml"],
         "gradle": ["build.gradle", "build.gradle.kts"], "gradlew": ["build.gradle", "build.gradle.kts"]}
CODE = set(MARKS) | {"shell", "sql", "css", "scss", "html", "code"}
# Two packs pass a source file where the tool expects a project file; without -q the tools say how many tests ran
CORRECT = [(r"(mvn\S* checkstyle:check) -f \$1", r"\1"), (r"(dotnet format --verify-no-changes) \$1", r"\1 --include $1"),
           (r"((?:mvnw?|gradlew) test) -q\b", r"\1")]
BUILTIN = {"cd", "[", "[[", "test", "command", "if", "for", "while", "source", ".", "set", "export", "!", "{"}


class Check(NamedTuple):
    """The commands for some of the changed files."""
    pack: str                # empty: from the project's conf
    folder: str              # where they run, "" is the top of the project
    lint: Optional[str]
    test: Optional[str]
    files: List[Json]        # the targets for lint


class Choice(NamedTuple):
    checks: List[Check]
    no_lint: Dict[str, str]  # code files without a lint command, and why
    no_test: Dict[str, str]
    no_code: List[str]       # data and documents
    errors: Dict[str, str]   # "lint" or "test": a command in the conf that cannot be read


# ---- The language pack of a file ----

def by_folder(tree: Iterable[str]) -> Dict[str, List[str]]:
    names: Dict[str, List[str]] = {}
    for known in tree:
        folder, _, name = known.rpartition("/")
        names.setdefault(folder, []).append(name)
    return names


def nearest(path: str, marks: List[List[str]], names: Dict[str, List[str]]) -> Optional[str]:
    """The closest project file above a path."""
    for group in marks:
        folder = path
        while folder:
            folder = folder.rpartition("/")[0]
            for mark in group:
                for name in sorted(names.get(folder, [])):
                    if fnmatch.fnmatchcase(name, mark):
                        return f"{folder}/{name}" if folder else name
    return None


def command_of(pack: str, key: str) -> Optional[str]:
    conf = PACKS / pack / "pack.conf" if PACKS else None
    command = setting(conf, key) if conf and conf.is_file() else None
    for wrong, right in CORRECT:
        command = re.sub(wrong, right, command) if command else command
    return command


class Pack(NamedTuple):
    name: str
    folder: str
    lint: Optional[str]
    test: Optional[str]
    no_lint: str = ""
    no_test: str = ""


def pack_of(path: str, names: Dict[str, List[str]], read: Callable[[str], str]) -> Union[Pack, str]:
    """The pack for a file, or why there is none."""
    kind = kind_of(path)
    if kind not in MARKS:
        return "no language pack checks this file type"
    if not PACKS or not PACKS.is_dir():
        return "no command for this file type in cognitive-core.conf, and the language packs are not installed here"
    mark = nearest(path, MARKS[kind], names)
    if mark is None and kind not in ("python", "perl"):
        return f"no {' or '.join(m for group in MARKS[kind] for m in group)} above it"
    folder = (mark or "").rpartition("/")[0]
    if kind == "js":
        return pack_of_js(path, folder, names, read)
    name = kind
    if kind in ("java", "jsp"):
        text = read(mark or "")
        name = "struts-jsp" if kind == "jsp" or "struts" in text else \
            "spring-boot" if re.search(r"spring-?boot|springframework\.boot|gradle", text + (mark or "")) else "java"
    return Pack(name, folder, command_of(name, "CC_LINT_COMMAND"), command_of(name, "CC_TEST_COMMAND"))


def pack_of_js(path: str, folder: str, names: Dict[str, List[str]], read: Callable[[str], str]) -> Union[Pack, str]:
    """package.json says which tools a project uses. In a project of many packages the upper ones count too."""
    used: Set[str] = set()
    place: Optional[str] = path
    while place:
        place = nearest(place, MARKS["js"], names)
        if place:
            try:
                content = json.loads(read(place))
                for key in ("dependencies", "devDependencies"):
                    used |= set(content.get(key) or {})
            except (ValueError, AttributeError, TypeError):
                return f"{place} cannot be read"
            place = place.rpartition("/")[0]
    angular = nearest(path, [["angular.json"]], names)
    if angular:
        return Pack("angular", angular.rpartition("/")[0], command_of("angular", "CC_LINT_COMMAND"),
                    command_of("angular", "CC_TEST_COMMAND"))
    name = "react" if "react" in used else "node"
    tools = {t: command_of(p, "CC_TEST_COMMAND") for t, p in (("vitest", "react"), ("jest", "node")) if t in used}
    lint = command_of(name, "CC_LINT_COMMAND") if "eslint" in used else None
    return Pack(name, folder, lint, next(iter(tools.values())) if len(tools) == 1 else None,
                "package.json names no eslint", f"package.json names {'both vitest and jest' if tools else 'no vitest or jest'}")


def choose_commands(settings: Json, targets: List[Json], tree: Iterable[str], read: Callable[[str], str]) -> Choice:
    """Sort the changed files by the commands that check them."""
    own: Dict[str, Optional[str]] = {}
    errors: Dict[str, str] = {}
    for word, key in (("lint", "CC_LINT_COMMAND"), ("test", "CC_TEST_COMMAND")):
        try:
            own[word] = project_setting(settings, key)
        except StepError as error:
            errors[word] = str(error)
    suffixes = tuple((project_setting(settings, "CC_LINT_EXTENSIONS") or "").split())
    names = by_folder(tree)
    packs: Dict[Tuple[str, str, Optional[str], Optional[str]], List[Json]] = {}
    lint_files, no_code = [], []
    no_lint: Dict[str, str] = {}
    no_test: Dict[str, str] = {}
    for target in targets:
        path = target["path"]
        if is_example(path):  # its values must not get into the output of a tool
            no_code.append(path)
            continue
        by_conf = {w: bool(own.get(w) or w in errors) and (not suffixes or path.endswith(suffixes)) for w in ("lint", "test")}
        there = bool(target["new_blob"])
        if by_conf["lint"] and there:
            lint_files.append(target)
        if kind_of(path) not in CODE:
            if there and not by_conf["lint"]:
                no_code.append(path)
            continue
        if all(by_conf.values()):
            continue
        pack = pack_of(path, names, read)
        if isinstance(pack, str):
            pack = Pack("", "", None, None, pack, pack)
        lint, test = (None if by_conf["lint"] else pack.lint), (None if by_conf["test"] else pack.test)
        if there and not by_conf["lint"] and not pack.lint:
            no_lint[path] = pack.no_lint
        if not by_conf["test"] and not pack.test:
            no_test[path] = pack.no_test
        if lint or test:
            packs.setdefault((pack.name, pack.folder, lint, test), []).extend([target] if there and lint else [])
    checks = [Check("", "", own.get("lint"), own.get("test"), lint_files)] if own.get("lint") or own.get("test") else []
    checks += [Check(*key, files) for key, files in sorted(packs.items(), key=lambda x: [str(k) for k in x[0]])]
    return Choice(checks, no_lint, no_test, no_code, errors)


def project_setting(settings: Json, key: str) -> Optional[str]:
    """A command of the project's conf. One that only prints a text is none."""
    value = conf_value(settings, key)
    return value if value and alternatives(value) else None


# ---- One command out of `a || b || echo nothing` ----

def alternatives(command: str) -> List[str]:
    """The parts between `||`, without those that only hide a failure and without `2>/dev/null`."""
    parts, quote, depth, begin, at = [], "", 0, 0, 0
    while at < len(command):
        char = command[at]
        if quote:
            quote = "" if char == quote else quote
        elif char in "'\"":
            quote = char
        elif char in "({":
            depth += 1
        elif char in ")}":
            depth -= 1
        elif command.startswith("||", at) and depth == 0:
            parts.append(command[begin:at])
            at += 1
            begin = at + 1
        at += 1
    parts.append(command[begin:])
    parts = [re.sub(r"\s*(?:&|[12])?>\s*/dev/null(?:\s+2>&1)?", "", p).strip() for p in parts]
    return [p for p in parts if p and not re.match(r"(echo|printf|true|:|exit\s+0)(\s|$)", p)]


def usable(command: str, copies: Copies, copy: Path, folder: str, python_changed: bool) -> Tuple[str, str]:
    """The command as it can run in this copy, and why it cannot."""
    try:
        words = shlex.split(command)
    except ValueError:
        return command, ""
    while words and re.match(r"[A-Za-z_]\w*=", words[0]):
        words.pop(0)
    if not words or words[0] in BUILTIN or words[0][0] in "($":
        return command, ""
    program, tool = words[0], words[0].rsplit("/", 1)[-1]
    here = copy / folder
    marks = NEEDS.get(tool)
    if marks and not any((here / m).is_file() for m in marks):
        return command, f"{tool} needs a {' or '.join(marks)}"
    path = copies.environment(copy).get("PATH", os.defpath)
    if "/" in program:
        place = here / program
        while not place.is_file() and tool in ("mvnw", "gradlew") and inside_of(place.parent, copy):
            place = place.parent.parent / tool  # the starter of a project of many parts lies at its top
        if not place.is_file():
            return command, f"{program} does not exist"
        command = command.replace(program, os.path.relpath(place, here) if place != here / program else program, 1)
        found: Optional[str] = str(place)
    else:
        found = shutil.which(program, path=path)
        if not found:
            return command, f"{program} is not installed"
    if tool == "npx":
        flags = [w for w in words[1:] if w.startswith("-")]
        name = next((w for w in words[1:] if not w.startswith("-")), "")
        folders = [here, *[p for p in here.parents if inside_of(p, copy) or p == copy]]
        if name and not any(f in ("-p", "-c", "--package", "--call") for f in flags) \
                and not any((f / "node_modules/.bin" / name).exists() for f in folders):
            return command, f"{name} is not in node_modules"
    python = python_of(Path(str(found)), path, python_changed)
    return command, copies.wrong_python(python, copy) if python else ""


def inside_of(path: Path, folder: Path) -> bool:
    return folder in path.parents


def python_of(program: Path, path: str, python_changed: bool) -> Optional[str]:
    """The Python that a command uses, as far as this can be seen."""
    if re.match(r"python[\d.]*$", program.name):
        return str(program)
    with program.open("rb") as file:
        head = file.read(600).decode("utf-8", "replace")
    named = re.match(r"#!\s*(\S*/python[\d.]*)", head) or re.match(r"#!/bin/sh\n'''exec' [\"']?([^\"'\n]*/python[\d.]*)", head)
    if named:
        return named.group(1)
    if re.match(r"#!.*\benv\b.*\bpython", head) or python_changed and program.name in ("bash", "sh", "make", "tox"):
        return shutil.which("python3", path=path)
    return None


def pick(command: str, copies: Copies, copy: Path, folder: str, python_changed: bool) -> Tuple[Optional[str], str]:
    """The first alternative that can run, or why none can."""
    reasons = []
    for part in alternatives(command):
        ready, reason = usable(part, copies, copy, folder, python_changed)
        if not reason:
            return ready, ""
        reasons.append(reason)
    return None, "; ".join(reasons)
