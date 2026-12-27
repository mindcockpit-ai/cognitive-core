"""Throwaway copies of the project, and running a command in one (#463).

Installed packages (node_modules, Python environments) are copied into them, never
linked: a write through a link would change the project. Nothing is installed.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Dict, List, NamedTuple, Optional, Set

from cc_base import PRIVATE_ENV, SERVICE_ENV, PRIVATE_KEY, Run, git, hide_secrets

MAX_PACKAGES_BYTES = 2 * 1024 ** 3
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")


class Done(NamedTuple):
    exit: Optional[int]  # None: stopped by the time limit
    output: str
    seconds: int


def inside(path: str, folder: Path) -> bool:
    return path == str(folder) or path.startswith(str(folder) + os.sep)


def within(path: str, folder: str) -> bool:
    return not folder or path == folder or path.startswith(folder + "/")


class Copies:
    """Throwaway copies of the project, one per use."""

    def __init__(self, run: Run, work: Path) -> None:
        self.run, self.work = run, work
        self.repo = run.repo.resolve()
        self.saved = work / "packages"       # one real copy; the copies below share its files, never the project's
        self.packages: List[str] = []        # folders that are in it
        self.problems: List[str] = []        # packages that are not, or not completely
        self.looks: Dict[str, Path] = {}
        self.running: Set[int] = set()       # process groups
        self.stopped = False
        self.save_packages()

    def stop(self) -> None:
        """End everything that runs in the copies and start nothing more."""
        self.stopped = True
        for group in list(self.running):
            end_group(group)

    def save_packages(self) -> None:
        found = []
        for raw in git(self.repo, "ls-files", "-o", "--directory", "-z").split(b"\0"):
            name = os.fsdecode(raw).rstrip("/")
            folder = self.repo / name
            if not name or not (folder.name == "node_modules" or (folder / "pyvenv.cfg").is_file()):
                continue
            if folder.is_symlink():
                self.problems.append(f"{name} is a link and was not copied")
            elif folder.is_dir():
                found.append(name)
        size = sum(os.lstat(os.path.join(place, file)).st_size
                   for name in found for place, _, files in os.walk(self.repo / name) for file in files)
        if size > MAX_PACKAGES_BYTES or size * 2 > shutil.disk_usage(self.work).free:
            self.problems.append(f"{', '.join(found)} not copied: {size // 1024 ** 2} MB are too much")
            return
        for name in found:
            left_out = self.copy_folder(name)
            self.packages.append(name)
            if left_out:
                self.problems.append(f"{name}: {left_out} links that lead out of the project folder were left out")

    def copy_folder(self, name: str) -> int:
        """Copy one folder of packages. Links in it stay links, except those a write could follow to a foreign place."""
        source, left_out = self.repo / name, 0
        for place, folders, files in os.walk(source):
            target = self.saved / name / os.path.relpath(place, source)
            target.mkdir(parents=True, exist_ok=True)
            for item in folders + files:
                old = os.path.join(place, item)
                if os.path.islink(old):
                    goal = os.readlink(old)
                    leads = os.path.normpath(os.path.join(place, goal))
                    # The Python program itself is always a link to the one of the computer
                    if (os.path.isabs(goal) or not inside(leads, self.repo)) and source.name == "node_modules" \
                            or os.path.isabs(goal) and inside(goal, self.repo):
                        left_out += 1
                    else:
                        os.symlink(goal, target / item)
                elif os.path.isfile(old):
                    shutil.copy2(old, target / item)
        return left_out

    def look(self, folder: str) -> Path:
        """A copy only to look which programs are there."""
        if folder not in self.looks:
            self.looks[folder] = self.new("head", folder)
        return self.looks[folder]

    def new(self, side: str, folder: str = "") -> Path:
        """A fresh copy with the packages that commands in this folder can use."""
        copy = Path(tempfile.mkdtemp(prefix=f"{side}-", dir=self.work)) / "project"
        git(self.repo, "clone", "-q", "--shared", "--no-checkout", "--template=", str(self.repo), str(copy))
        git(copy, "remote", "remove", "origin")
        git(copy, "-c", "core.hooksPath=/dev/null", "-c", "advice.detachedHead=false", "checkout", "-q", "-B", "review",
            self.run.settings[side])
        for name in self.packages:
            home = name.rpartition("/")[0]
            if os.path.lexists(copy / name) or not (within(home, folder) or within(folder, home)):
                continue  # this side has it in git, or it belongs to another part of the project
            shutil.copytree(self.saved / name, copy / name, symlinks=True, copy_function=share)
            if (copy / name / "pyvenv.cfg").is_file():
                self.move_environment(copy, copy / name)
        return copy

    def move_environment(self, copy: Path, folder: Path) -> None:
        """The programs of a Python environment name its folder. Let them name the copy."""
        for file in (folder / "bin").glob("*"):
            if file.is_symlink() or not file.is_file() or file.stat().st_size > 200_000:
                continue
            text, mode = file.read_bytes(), file.stat().st_mode
            if os.fsencode(self.repo) in text and b"\0" not in text:
                file.unlink()  # it shares its content with the other copies
                file.write_bytes(text.replace(os.fsencode(self.repo) + b"/", os.fsencode(copy) + b"/"))
                file.chmod(mode)

    def environment(self, copy: Path) -> Dict[str, str]:
        """The variables of the user without private ones, and with the copy in place of the project."""
        own = re.compile(re.escape(str(self.repo)) + r"(?=[/:]|$)")
        env = {k: own.sub(lambda _: str(copy), v) for k, v in os.environ.items()
               if not PRIVATE_ENV.search(k) and not SERVICE_ENV.search(k)}
        temporary = copy.parent / "tmp"
        temporary.mkdir(exist_ok=True)
        env.update(TMPDIR=str(temporary), TERM="dumb", CI="true", PYTHONDONTWRITEBYTECODE="1",
                   npm_config_offline="true", npm_config_update_notifier="false", COREPACK_ENABLE_NETWORK="0")
        return env

    def execute(self, command: List[str], copy: Path, folder: str, seconds: float) -> Done:
        """Run one command without input, private variables or survivors."""
        env = self.environment(copy)
        begin = time.monotonic()
        log = copy.parent / "output"
        code: Optional[int]
        with log.open("wb") as sink:
            if self.stopped:
                return Done(None, "", 0)
            try:
                process = subprocess.Popen(command, cwd=copy / folder, env=env, stdin=subprocess.DEVNULL, stdout=sink,
                                           stderr=subprocess.STDOUT, start_new_session=True)
            except OSError as error:
                return Done(127, str(error), 0)
            self.running.add(process.pid)
            try:
                code = process.wait(timeout=0 if self.stopped else seconds)
            except subprocess.TimeoutExpired:
                code = None
            finally:  # the whole group, also what the command left in the background, also when the review is ended
                end_group(process.pid)
                self.running.discard(process.pid)
            process.wait()
        with log.open("rb") as source:
            size = source.seek(0, os.SEEK_END)
            source.seek(max(0, size - 2_000_000))
            text = source.read().decode("utf-8", "replace")
        text = ANSI.sub("", text).replace("\r", "\n")
        for path, name in ((str(copy) + "/", ""), (str(copy), "."), (env["TMPDIR"], "$TMPDIR")):
            text = text.replace(path, name)
        text = "[output withheld: contains a private key]" if PRIVATE_KEY.search(text) else hide_secrets(text)[0]
        return Done(code, text.strip("\n"), round(seconds if code is None else time.monotonic() - begin))

    def wrong_python(self, python: str, copy: Path) -> str:
        """Why this Python would import the code of the project folder instead of the copy. Empty: it does not."""
        ask = [python, "-c", "import json, sys; print(json.dumps(sys.path))"]
        try:
            answer = subprocess.run(ask, cwd=copy.parent, env=self.environment(copy), stdin=subprocess.DEVNULL,
                                    capture_output=True, text=True, timeout=20, check=True).stdout
            places = [p for p in json.loads(answer.splitlines()[-1]) if p]
        except (OSError, subprocess.SubprocessError, ValueError, IndexError):
            return "its Python does not start"
        text = "its Python environment points back to the project folder, so it would test the wrong code"
        for place in places:
            if inside(os.path.realpath(place), self.repo):
                return text
            for file in [*Path(place).glob("__editable__*"), *Path(place).glob("*.egg-link")]:
                if file.is_file() and str(self.repo) in file.read_text(encoding="utf-8", errors="replace"):
                    return text
        return ""


def end_group(group: int) -> None:
    try:
        os.killpg(group, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass


def share(source: str, target: str) -> None:
    """Both names for one file on the disk: fast, and only throwaway copies have it."""
    try:
        os.link(source, target)
    except OSError:
        shutil.copy2(source, target)
