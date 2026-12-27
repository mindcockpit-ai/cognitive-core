"""Named units (functions, classes, rules, statements) of a source file (#463).

One scanner for all languages with brackets: it blanks texts and comments, pairs
the brackets and reads the words before each `{`. A small table per language says
what a text looks like. This is no parser. When something does not add up, the
unit is marked as not sure, and the caller has to say so.
"""
from __future__ import annotations

import re
from bisect import bisect_right
from functools import lru_cache
from typing import Dict, List, Match, NamedTuple, Optional, Pattern, Tuple


class Unit(NamedTuple):
    name: str
    first: int  # line where the declaration starts, without comments and annotations above it
    last: int
    sure: bool


# ---- What a text looks like ----

COMMENT = r"/\*[\s\S]*?\*/"
LINE_COMMENT = r"//[^\n]*"
TEXT = r'"(?:\\.|[^"\\\n])*"'
CHAR = r"'(?:\\.[^'\n]*|[^\\'\n])'"
BLOCK_TEXT = r'"{3}(?:\\[\s\S]|[^\\])*?"{3}'
REGEX = (r"(?:(?<=[(,=:\[!&|?{};+*%~^])|(?<==>)|(?<=\breturn)|(?<=\bcase)|(?<=\btypeof))(?<!</)[ \t]*"
         r"/(?![/*>])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])+/[a-z]*")
# In JSX text and comments an apostrophe between two letters is no quote
JS_TEXT = r"(?:(?<![A-Za-z0-9])|(?<=\breturn)|(?<=\bcase))'(?:\\[\s\S]|[^'\\\n])*'"

TOKENS: Dict[str, List[str]] = {
    "java": [COMMENT, LINE_COMMENT, BLOCK_TEXT, TEXT, CHAR],
    "js": [COMMENT, r"(?<!:)" + LINE_COMMENT, TEXT, JS_TEXT, REGEX],
    "csharp": [COMMENT, LINE_COMMENT, r'\$*(?P<raw>"{3,})[\s\S]*?(?P=raw)', r'(?:@\$?|\$@)"(?:""|[^"])*"',
               r'\$"', TEXT, CHAR, r"(?m:^[ \t]*#[^\n]*)"],
    "go": [COMMENT, LINE_COMMENT, r"`[^`]*`", TEXT, CHAR],
    "rust": [r"/\*(?:[^*/]|\*(?!/)|/(?!\*)|/\*[\s\S]*?\*/)*\*/", LINE_COMMENT,
             r'\bb?r(?P<raw>#*)"[\s\S]*?"(?P=raw)', r'"(?:\\[\s\S]|[^"\\])*"', CHAR],
    "css": [COMMENT, r"\\.", r"url\([^)\n]*\)", TEXT, r"'(?:\\.|[^'\\\n])*'"],
    "scss": [COMMENT, r"\\.", r"url\([^)\n]*\)", LINE_COMMENT, r"#\{[^{}\n]*\}", TEXT, r"'(?:\\.|[^'\\\n])*'"],
    "sql": [COMMENT, r"--[^\n]*", r"(?P<tag>\$\w*\$)[\s\S]*?(?P=tag)", r"'(?:''|[^'])*'", r'"[^"\n]*"', r"`[^`\n]*`"],
}
TOKENS["sql_names"] = TOKENS["sql"][:4]
LANGUAGES = {
    ".java": "java", ".kt": "java", ".scala": "java",
    ".js": "js", ".jsx": "js", ".mjs": "js", ".cjs": "js", ".ts": "js", ".tsx": "js",
    ".cs": "csharp", ".go": "go", ".rs": "rust", ".css": "css", ".scss": "scss", ".sql": "sql",
    ".html": "html", ".htm": "html", ".vue": "html", ".pl": "perl", ".pm": "perl", ".t": "perl", ".jsp": "jsp",
}
KINDS = frozenset(LANGUAGES.values())


@lru_cache(maxsize=None)
def tokens(language: str) -> Pattern[str]:
    return re.compile("|".join(f"(?:{t})" for t in TOKENS[language]) + {"js": r"|[`{}]", "csharp": r"|[{}]"}.get(language, ""))


NESTED = {"`": ("`", "${"), '$"': ('"', "{")}  # texts that can hold code: how they end, how the code in them begins


def nested_end(text: str, at: int, language: str, begin: str) -> int:
    """End of a text that begins at `at` and may hold code with more such texts. -1: it never ends."""
    quote, opener = NESTED[begin]
    at += len(begin)
    while at < len(text):
        if text[at] == "\\":
            at += 2
        elif text[at] == quote:
            return at + 1
        elif begin == '$"' and text[at:at + 2] in ("{{", "}}"):
            at += 2
        elif begin == '$"' and text[at] == "\n":
            return -1
        elif text.startswith(opener, at):
            depth, at = 1, at + len(opener)
            while depth:
                match = tokens(language).search(text, at)
                if match is None:
                    return -1
                at = match.end()
                if match.group() in NESTED:
                    at = nested_end(text, match.start(), language, match.group())
                    if at < 0:
                        return -1
                elif match.group() in "{}":
                    depth += 1 if match.group() == "{" else -1
        else:
            at += 1
    return -1


def blank(text: str, language: str) -> str:
    """The same length and lines, with spaces instead of comments, and a quote and spaces instead of texts."""
    out, at = [], 0
    while True:
        match = tokens(language).search(text, at)
        if match is None:
            return "".join(out) + text[at:]
        end = match.end()
        if match.group() in NESTED and language in ("js", "csharp"):
            end = nested_end(text, match.start(), language, match.group())
            end = match.end() if end < 0 else end
        elif match.group() in ("{", "}"):
            out.append(text[at:end])
            at = end
            continue
        gap = re.sub(r"[^\n]", " ", text[match.start():end])
        no_text = match.group().startswith(("//", "/*", "--", "\n")) or (language == "csharp" and match.group().lstrip()[:1] == "#")
        out += [text[at:match.start()], gap if no_text else '"' + gap[1:-1] + '"' * (len(gap) > 1)]
        at = end


# ---- Brackets ----

MAX_HEADER = 4000  # characters before a `{` that are searched for its name


def pairs(code: str) -> Tuple[Dict[int, int], bool]:
    """Partner of every bracket, in both directions. False when they do not add up."""
    partner: Dict[int, int] = {}
    stack: List[int] = []
    good = True
    for match in re.finditer(r"[(){}\[\]]", code):
        char, at = match.group(), match.start()
        if char in "({[":
            stack.append(at)
        elif stack and code[stack[-1]] + char in ("()", "{}", "[]"):
            partner[at] = stack[-1]
            partner[stack.pop()] = at
        else:
            good = False
            while stack and code[stack[-1]] + char not in ("()", "{}", "[]"):
                stack.pop()
            if stack:
                partner[at] = stack[-1]
                partner[stack.pop()] = at
    return partner, good and not stack


NEXT_ENTRY = re.compile(r"\s*,\s*(?:(?:async|get|set|static)\s+)?[\w$\"\[][\w$ .\]]*\s*[:(]")  # of an object


def header_start(code: str, brace: int, partner: Dict[int, int], language: str, most: int = MAX_HEADER) -> int:
    """Where the statement begins that leads to this `{`."""
    at, limit = brace - 1, max(0, brace - most)
    while at >= limit:
        char = code[at]
        if char in ")]" and at in partner:
            at = partner[at]
        elif char == "}":
            # A type such as Promise<{ a: T }> or ({ a }: Props) goes on after its bracket, a block does not
            if at not in partner or NEXT_ENTRY.match(code, at + 1) or language in ("css", "scss") or not re.match(r"\s*[>,|&\[=){]", code[at + 1:brace + 1]):
                return at + 1
            at = partner[at]
        elif char in ";{([":
            return at + 1
        at -= 1
    return limit


# ---- Names ----

CONTROL = frozenset("if for while switch catch return with try else do new await typeof throw function super".split())
MORE_CONTROL = CONTROL | frozenset("foreach using lock fixed synchronized when sizeof this".split())
TYPE = re.compile(r"\b(?:class|interface|enum|struct|trait|record|union|@interface)\s+(?:class\s+|struct\s+)?([A-Za-z_$][\w$]*)")
FUNCTION = {
    "js": re.compile(r"\bfunction\b\s*\*?\s*([A-Za-z_$][\w$]*)"),
    "go": re.compile(r"(?:^|\n)[ \t]*func\s+(?:\([^)]*\)\s*)?([A-Za-z_]\w*)"),
    "rust": re.compile(r"\bfn\s+([A-Za-z_]\w*)"),
}
GO_TYPE = re.compile(r"(?:^|\n)[ \t]*(?:type\s+)?(?!var\b)([A-Za-z_]\w*)(?:\[[^\n]*\])?\s+(?:struct|interface)\s*$")
RUST_IMPL = re.compile(r"^\s*(?:unsafe\s+)?impl\b(?:.*\bfor\b)?\s*(?:<[^{]*?>\s*)?&?(?:[\w:]+::)?([A-Za-z_]\w*)", re.S)
# What stands before the block of a function without a name, its (...) emptied: `const f: T = async (  ) =>`, `f: function (  )`
VALUE = r"(?:async\b\s*)?(?:(?:<[^=()]*>\s*)?(?:\([^()]*\)|[A-Za-z_$][\w$]*)\s*(?::[^=]*)?[=-]>|(?:[^=;\n]*\|\|\s*)?function\b\s*\*?\s*\([^()]*\)\s*(?::[^=]*)?)\s*$"
ASSIGNED = re.compile(r"(?<![\w$#])(?<!\btype )([A-Za-z_$#][\w$]*)[ \t]*(?:[?!]?:(?!:)(?:[^=;]|=>)*?)?\s*(?::=|(?<![=!<>:])=(?![=>]))\s*" + VALUE)
PROPERTY = re.compile(r"(?:^|[,{\n])\s*([A-Za-z_$][\w$]*)\s*:\s*" + VALUE)
MARKS = {"java": r"@(?!interface\b)[\w.]+", "js": r"@[\w.]+", "csharp": r"(?=\[)", "rust": r"#!?(?=\[)"}


def after_marks(code: str, at: int, end: int, language: str, partner: Dict[int, int]) -> int:
    """Skip white space and the annotations, attributes or decorators in front of a declaration."""
    while True:
        while at < end and code[at].isspace():
            at += 1
        match = re.compile(MARKS[language]).match(code, at) if language in MARKS else None
        if match is None or (language == "csharp" and code[at] != "["):
            return at
        at = match.end()
        after = at + len(code[at:end]) - len(code[at:end].lstrip())
        if after < end and code[after] in "([" and after in partner:
            at = partner[after] + 1


def groups(code: str, start: int, end: int, partner: Dict[int, int]) -> List[Tuple[int, int]]:
    """The (...) of a statement, without the ones inside other brackets."""
    found, at = [], start
    while at < end:
        if code[at] in "({[" and at in partner:
            if code[at] == "(":
                found.append((at, partner[at]))
            at = partner[at]
        at += 1
    return found


def flat(code: str, start: int, end: int, partner: Dict[int, int]) -> str:
    """A statement with nothing between its ( and )."""
    text = code[start:end]
    for opening, closing in groups(code, start, end, partner):
        text = text[:opening - start + 1] + re.sub(r"[^\n]", " ", code[opening + 1:closing]) + text[closing - start:]
    return text


def method(code: str, start: int, end: int, language: str, partner: Dict[int, int]) -> Optional[Tuple[str, int]]:
    """Name and its place, for `name(...)` in front of a block."""
    found = groups(code, start, end, partner)
    for opening, closing in reversed(found) if language == "js" else found:
        before = code[start:opening].rstrip()
        if before.endswith(">"):  # type parameters stand between the name and its (
            depth = 0
            for place in range(len(before) - 1, -1, -1):
                if before[place] == ">" and before[place - 1:place] not in ("=", "-"):
                    depth += 1
                elif before[place] == "<":
                    depth -= 1
                    if not depth:
                        before = before[:place]
                        break
        match = re.search(r"(?:\b(\w+)\s+)?([A-Za-z_$#][\w$]*)\s*$", before)
        if not match or match.group(2) in (CONTROL if language == "js" else MORE_CONTROL) or match.group(1) == "new":
            if match and language != "js":
                return None
            continue
        rest = code[closing + 1:end].strip()
        if language == "js" and rest and not rest.startswith(":"):
            return None
        return match.group(2), start + match.start(2)
    return None


def last_of(pattern: Pattern[str], text: str) -> Optional[Match[str]]:
    """The match that begins last. A search finds the first one, which may start too early."""
    found = pattern.search(text)
    while found:
        later = pattern.search(text, found.start(1) + 1)
        if later is None:
            return found
        found = later
    return None


def named(code: str, start: int, brace: int, language: str, partner: Dict[int, int], around: str) -> Optional[Tuple[str, int]]:
    """Name of the unit whose block begins at `brace`, and a place in the first line of its declaration."""
    header = flat(code, start, brace, partner)
    if re.search((r"(?:[:<|&,(=]" if language == "js" else r"(?:[(=]") + r"|\bnew\s+[\w.<>]+\s*(?:\([^()]*\))?)\s*$", header) and not header.rstrip().endswith("=>"):
        return None  # a type or a value, not a body
    if language == "go":
        match = None
        for match in FUNCTION["go"].finditer(header):
            pass
        match = match or GO_TYPE.search(header) or re.search(r"([A-Za-z_]\w*)\s*(?::=|=)\s*func\s*\(", header)
        return (match.group(1), start + match.end() - len(match.group().lstrip())) if match else None
    if language == "rust":
        match = FUNCTION["rust"].search(header) or TYPE.search(header) or RUST_IMPL.match(header) \
            or re.search(r"\blet\s+(?:mut\s+)?(\w+)\s*(?::[^=]*)?=\s*(?:move\s*)?\|[^|]*\|[^{]*$", header)
        return (match.group(1), start) if match else None
    arrow = header.rstrip().endswith(("=>", "->"))
    if not arrow:
        found = list(TYPE.finditer(header))
        if found and language != "js" and "(" in header[:found[0].start()]:
            found = []
        if found and not re.search(r"[=(]\s*$", header[:found[-1].start()]):
            return found[-1].group(1), start + found[-1].start()
    if language == "js":
        match = None
        for match in FUNCTION["js"].finditer(header):
            pass
        if match and not arrow:
            return match.group(1), start + match.start()
    if arrow or re.search(r"\bfunction\b\s*\*?\s*\(", header):
        match = last_of(ASSIGNED, header) or last_of(PROPERTY, header)
        return (match.group(1), start + match.start(1)) if match else None
    found_method = method(code, start, brace, language, partner)
    if found_method:
        return found_method
    if language == "java" and around and header.split()[-1:] == [around]:
        return around, start  # constructor of a record without its parameters
    if language == "csharp" and around and "(" not in header and "=" not in header:
        match = re.match(r"\s*(?:[\w<>\[\],.?]+\s+)+([A-Za-z_]\w*)\s*$", header)
        if match and not TYPE.search(header) and "namespace" not in header:
            return match.group(1), start
    return None


# ---- Units per language ----

def line_starts(text: str) -> List[int]:
    return [0] + [m.end() for m in re.finditer("\n", text)]


def indent_of(text: str, starts: List[int], line: int) -> int:
    body = text[starts[line - 1]:].split("\n", 1)[0].expandtabs(4)
    return len(body) - len(body.lstrip())


def end_by_indent(text: str, starts: List[int], first: int) -> int:
    """Last line of a block when only its indentation is known."""
    level, last = indent_of(text, starts, first), first
    for line in range(first + 1, len(starts) + 1):
        body = text[starts[line - 1]:].split("\n", 1)[0].strip()
        if body and indent_of(text, starts, line) <= level and body[0] not in "{)":
            return line if body[0] == "}" else last
        last = line if body else last
    return last


def bracket_units(text: str, language: str) -> List[Unit]:
    code = blank(text, language)
    partner, good = pairs(code)
    starts = line_starts(text)
    found: List[Unit] = []
    types: List[Tuple[int, int, str]] = []

    def line_of(at: int) -> int:
        return bisect_right(starts, at)

    def add(name: str, at: int, brace: int, end: int) -> None:
        first, last = line_of(at), line_of(end)
        # The closing bracket stands below the declaration or its `{`. Otherwise something was read wrongly
        fits = first == last or indent_of(text, starts, last) in (
            indent_of(text, starts, first), indent_of(text, starts, line_of(brace)))
        sure = good and fits
        found.append(Unit(name, first, last if sure else end_by_indent(text, starts, first), sure))

    for match in re.finditer(r"\{", code):
        brace = match.start()
        if brace not in partner:
            continue
        start = after_marks(code, header_start(code, brace, partner, language), brace, language, partner)
        if language in ("css", "scss"):
            name = " ".join(re.sub(COMMENT + ("|" + LINE_COMMENT if language == "scss" else ""), " ", text[start:brace]).split())
            if name:
                add(name, start, brace, partner[brace])
            continue
        types = [t for t in types if brace < t[1]]
        hit = named(code, start, brace, language, partner, types[-1][2] if types else "")
        if not hit:
            continue
        name, place = hit
        if language in ("js", "go"):  # no semicolon has to stand before it: the declaration starts in the line of its name
            line = starts[line_of(place) - 1]
            place = max(start, line + len(code[line:place]) - len(code[line:place].lstrip()))
        else:
            place = start
        if TYPE.search(code[start:brace]) or language == "rust":
            types.append((brace, partner[brace], name))
        end = partner[brace]
        add(name, place, brace, end)
    found += short_functions(code, partner, language, good, starts)
    return found


JS_TYPE = re.compile(r"\b(?:interface\s+[\w$]+|type\s+[\w$]+\s*(?:<[^={;]*>)?\s*=)[^{;=]*\{")
CSHARP_SHORT = re.compile(r"\s*(?:[\w.]+(?:<[^()]*>)?[\[\],?]*\s+)+([A-Za-z_]\w*)\s*(?:<[^()]*>\s*)?(?:\([^()]*\)[^=]*)?$")


def short_functions(code: str, partner: Dict[int, int], language: str, good: bool, starts: List[int]) -> List[Unit]:
    """Functions without a block: `const f = (x) => x + 1;` and `public int F(int x) => x;`"""
    if language not in ("js", "csharp"):
        return []
    found, seen = [], set()
    types = [(m.end() - 1, partner.get(m.end() - 1, 0)) for m in JS_TYPE.finditer(code)] if language == "js" else []
    for arrow in re.finditer(r"=>(?!\s*\{)", code):
        start = header_start(code, arrow.start(), partner, language, 600)
        if start and code[start - 1] in "([" or any(a < arrow.start() < b for a, b in types):
            continue  # an argument, or the type of a function
        start = after_marks(code, start, arrow.start(), language, partner)
        head = flat(code, start, arrow.end(), partner)
        match = last_of(ASSIGNED, head) or last_of(PROPERTY, head) if language == "js" \
            else CSHARP_SHORT.match(head[:-2]) if "=" not in head[:-2] else None
        if not match or (start, match.start(1)) in seen:
            continue  # nothing with a name, or the second arrow of `a => b => c`
        seen.add((start, match.start(1)))
        if language == "js":
            line = code.rfind("\n", 0, start + match.start(1)) + 1
            start = max(start, line + len(code[line:]) - len(code[line:].lstrip()))
        end = arrow.end()
        while end < len(code) and code[end] not in ";,)}]":
            if code[end] in "({[" and end in partner:
                end = partner[end]
            elif code[end] == '"':
                end = max(end, code.find('"', end + 1))
            elif code[end] == "\n" and code[arrow.end():end].strip() and language == "js" \
                    and not re.match(r"\s*[.?:&|+*/<)-]", code[end:end + 200]):
                break
            end += 1
        last = end if end < len(code) and code[end] == ";" else end - 1
        found.append(Unit(match.group(1), bisect_right(starts, start), bisect_right(starts, last), good))
    return found


CREATE = re.compile(r"^[ \t]*CREATE\s+(?:(?!TABLE|VIEW|PROC|FUNC|TRIGGER|INDEX|PACKAGE|TYPE|SEQUENCE)[\w=`@%]+\s+)*"
                    r"(TABLE|MATERIALIZED\s+VIEW|VIEW|PROC(?:EDURE)?|FUNCTION|TRIGGER|INDEX|PACKAGE(?:\s+BODY)?|TYPE(?:\s+BODY)?|SEQUENCE)"
                    r"\s+(?:CONCURRENTLY\s+)?(?:IF\s+NOT\s+EXISTS\s+)?((?:\"[^\"\n]+\"|`[^`\n]+`|\[[^\]\n]+\]|[\w$]+)(?:\.(?:\"[^\"\n]+\"|`[^`\n]+`|\[[^\]\n]+\]|[\w$]+))*)", re.I | re.M)
SQL_STEP = re.compile(r"\bBEGIN\b|\bCASE\b|\bEND\s+(?:IF|LOOP|WHILE|REPEAT|FOR)\b|\bEND\b|;|^[ \t]*/[ \t]*$|^[ \t]*GO[ \t]*$|\(|\)", re.I | re.M)


def sql_units(text: str) -> List[Unit]:
    code = blank(text, "sql")
    starts = line_starts(text)
    found = []
    heads = list(CREATE.finditer(blank(text, "sql_names")))
    for number, head in enumerate(heads):
        stop = heads[number + 1].start() if number + 1 < len(heads) else len(code)
        routine = head.group(1).upper().startswith(("PROC", "FUNC", "TRIG", "PACK", "TYPE B"))
        block = routine and re.search(r"\bBEGIN\b", code[head.end():stop], re.I)
        depth, opened, end = 0, False, None
        for step in SQL_STEP.finditer(code, head.end(), stop):
            word = step.group().strip().upper()
            if word in ("BEGIN", "CASE", "("):
                depth, opened = depth + 1, opened or word == "BEGIN"
            elif word in ("END", ")"):
                depth -= 1
            elif word in ("/", "GO"):
                end = code.rfind("\n", 0, step.start()) if opened else step.start()
                break
            elif word == ";" and depth <= 0 and (opened or not block):
                end = step.end()
                break
        name = text[head.start(2):head.end(2)].strip('"`[]')
        first = bisect_right(starts, head.start() + len(head.group()) - len(head.group().lstrip()))
        package = head.group(1).upper().startswith("PACK")
        found.append(Unit(name, first, bisect_right(starts, (end or len(code.rstrip())) - 1), end is not None and not package))
    return found


REGION = re.compile(r"<(script|style)\b([^<>]*)>", re.I)


def html_units(text: str) -> List[Unit]:
    """Functions in script blocks and rules in style blocks, at their places in the file."""
    found: List[Unit] = []
    page = re.sub(r"<!--(?:[^-]|-(?!->))*-->", lambda m: re.sub(r"[^\n]", " ", m.group()), text)
    small, done = page.lower(), 0
    for region in REGION.finditer(page):
        kind = region.group(1).lower()
        close = small.find(f"</{kind}", region.end())
        if region.start() < done or close < 0:
            continue
        done = close
        if kind == "script" and re.search(r"type\s*=\s*[\"'](?!module|(?:text|application)/(?:java|ecma)script)", region.group(2)):
            continue
        language = "js" if kind == "script" else "scss" if "scss" in region.group(2) else "css"
        found += bracket_units("\n" * page.count("\n", 0, region.end()) + page[region.end():close], language)
    return found


PERL_SKIP = re.compile(r"^=[a-zA-Z][\s\S]*?(?:^=cut[^\n]*$|\Z)|^__(?:END|DATA)__$[\s\S]*", re.M)
PERL_HERE = re.compile(r"<<(~?)\s*([\"']?)([A-Za-z_]\w*)\2")


def perl_units(text: str) -> List[Unit]:
    """`sub` up to the `}` below it. Documentation and here-documents do not count."""
    lines = PERL_SKIP.sub(lambda m: re.sub(r"[^\n]", " ", m.group()), text).split("\n")
    waiting: List[Tuple[bool, str]] = []
    for number, line in enumerate(lines):
        if waiting:
            lines[number] = ""
            if (line.strip() if waiting[0][0] else line) == waiting[0][1]:
                waiting.pop(0)
        elif not line.lstrip().startswith("#"):
            waiting += [(bool(m.group(1)), m.group(3)) for m in PERL_HERE.finditer(line)]
    found = []
    ends: Dict[str, int] = {}    # by indentation: the next line below with `}` ...
    nexts: Dict[str, int] = {}   # ... and with another `sub`
    for number, line in reversed(list(enumerate(lines, 1))):
        close = re.match(r"([ \t]*)\}", line)
        if close:
            ends[close.group(1)] = number
        match = re.match(r"([ \t]*)sub\s+([A-Za-z_][\w:]*)", line)
        if not match or re.search(r";\s*$", line) and "{" not in line:
            continue
        if re.search(r"\{.*\}\s*$", line):
            found.append(Unit(match.group(2), number, number, True))
            continue
        end, after = ends.get(match.group(1)), nexts.get(match.group(1))
        nexts[match.group(1)] = number
        lost = end is None or (after is not None and after < end)
        found.append(Unit(match.group(2), number, (after - 1 if after else len(lines)) if lost else end, not lost))
    return found


@lru_cache(maxsize=256)
def units(text: str, language: str) -> Tuple[Unit, ...]:
    """All named units of a file, in the order of their first lines."""
    try:
        found = units_of(text, language)
    except RecursionError:  # texts nested in texts, a thousand times
        found = []
    return tuple(sorted(found, key=lambda u: (u.first, -u.last)))


def units_of(text: str, language: str) -> List[Unit]:
    return sql_units(text) if language == "sql" else html_units(text) if language == "html" \
        else perl_units(text) if language == "perl" else bracket_units(text, language) if language in TOKENS else []


def unit_around(text: str, language: str, first: int, last: int) -> Optional[Unit]:
    """The innermost unit that contains the lines."""
    around = [u for u in units(text, language) if u.first <= first and last <= u.last]
    return min(around, key=lambda u: (u.last - u.first, -u.first)) if around else None
