#!/usr/bin/env python3
"""Which lines of the project are in the packages of a run (#463)?

Usage: package_lines.py list <case> <run folder>            print them as ranges
       package_lines.py compare <case> <run folder> <file>  say which ones of <file> are gone; exit 1 when any is
"""
import json
import pathlib
import sys
from typing import Dict, List, Set, Tuple

Place = Tuple[str, str]  # path and side


def lines_in(run: pathlib.Path) -> Dict[Place, Set[int]]:
    found: Dict[Place, Set[int]] = {}
    sent = {i for p in run.glob("package-P*.json") for i in json.loads(p.read_text())["contains"]}
    for part in json.loads((run / "material.json").read_text())["material"]:
        if part["id"] in sent and part.get("from"):
            found.setdefault((part["path"], part["side"]), set()).update(range(part["from"], part["to"] + 1))
    for link in json.loads((run / "related.json").read_text())["links"]:
        if link["id"] in sent and link.get("line"):
            last = link["line"] + link["text"].rstrip("\n").count("\n")
            found.setdefault((link["path"], "link"), set()).update(range(link["line"], last + 1))
    return found


def ranges(numbers: Set[int]) -> List[Tuple[int, int]]:
    result: List[Tuple[int, int]] = []
    for n in sorted(numbers):
        if result and result[-1][1] == n - 1:
            result[-1] = (result[-1][0], n)
        else:
            result.append((n, n))
    return result


def main() -> int:
    mode, case, now = sys.argv[1], sys.argv[2], lines_in(pathlib.Path(sys.argv[3]))
    if mode == "list":
        for (path, side), numbers in sorted(now.items()):
            for first, last in ranges(numbers):
                print(case, path, side, first, last, sep="\t")
        return 0
    rows = [x.split("\t") for x in pathlib.Path(sys.argv[4]).read_text().splitlines() if not x.startswith("#")]
    rows = [r for r in rows if r[0] == case]
    gone = 0
    for _, path, side, first, last in rows:
        # A line may move from the related places into the changed code
        here = now.get((path, side), set()) | (now.get((path, "new"), set()) if side == "link" else set())
        missing = set(range(int(first), int(last) + 1)) - here
        gone += len(missing)
        for a, b in ranges(missing):
            print(f"  GONE    {path} ({side}) lines {a} to {b}")
    if not rows:
        print("  no saved lines for this case")
    print(f"  {'ok     ' if not gone else 'MISSING'} lines of the packages before #463, {gone} gone")
    return 1 if gone or not rows else 0


if __name__ == "__main__":
    sys.exit(main())
