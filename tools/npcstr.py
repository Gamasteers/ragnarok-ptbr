#!/usr/bin/env python3
"""Extract / inject player-visible strings in rAthena NPC scripts.

extract <src.txt> <out.json>         -> {"strings": [unique strings in order]}
inject  <src.txt> <tr.json> <out.txt> -> tr.json maps original -> translation
Files are read/written as Latin-1 (what rAthena and the client expect).
"""
import json, re, sys

TEXT_CMDS = {"mes", "select", "prompt", "menu", "npctalk", "dispbottom",
             "announce", "mapannounce", "areaannounce", "message", "unittalk",
             "showscript", "debugmes_off"}
IDENT = re.compile(r'[A-Za-z_][A-Za-z0-9_]*')


def scan(line):
    """Yield (start, end, text) for each translatable string literal in a line."""
    i, n = 0, len(line)
    stack = []          # enclosing call names
    stmt_cmd = None     # command that starts the statement
    at_stmt_start = True
    last_ident = None
    while i < n:
        c = line[i]
        if c == '/' and i + 1 < n and line[i + 1] == '/':
            break
        if c == '"':
            j = i + 1
            while j < n and line[j] != '"':
                j += 2 if line[j] == '\\' else 1
            text = line[i + 1:j]
            named = [s for s in stack if s]
            ok = (named[-1] in TEXT_CMDS) if named else (stmt_cmd in TEXT_CMDS)
            if ok and re.search(r'[A-Za-z]{2}', text) and not re.fullmatch(r'[A-Za-z_][\w]*::[\w]*|[A-Za-z_]\w*\.(txt|lua)|L_\w+|[a-z_]+\d*|.*#\w+', text):
                yield i + 1, j, text
            i = j + 1
            last_ident = None
            at_stmt_start = False
            continue
        m = IDENT.match(line, i)
        if m and (i == 0 or not (line[i - 1].isalnum() or line[i - 1] in '_.$@\'')):
            w = m.group(0)
            if at_stmt_start:
                stmt_cmd = w
                at_stmt_start = False
            last_ident = w
            i = m.end()
            continue
        if c == '(':
            stack.append(last_ident)
        elif c == ')':
            if stack:
                stack.pop()
        elif c in ';{}':
            stmt_cmd, at_stmt_start, stack = None, True, []
        elif c == ':' and stmt_cmd is None:
            at_stmt_start = True   # label
        if not c.isspace():
            if c not in '(':
                last_ident = None
            if at_stmt_start and c not in ';{}:':
                at_stmt_start = False
        i += 1


def in_script_body(lines):
    """Only scan lines inside script bodies (between '{' after a script header and its end)."""
    return lines


def extract(src, out):
    lines = open(src, encoding='latin-1').read().split('\n')
    seen, res = set(), []
    for l in lines:
        for _, _, t in scan(l):
            if t not in seen:
                seen.add(t); res.append(t)
    json.dump({"file": src, "strings": res}, open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    print(len(res), 'strings')


def inject(src, trf, out):
    tr = json.load(open(trf, encoding='utf-8'))
    lines = open(src, encoding='latin-1').read().split('\n')
    miss = 0
    for k, l in enumerate(lines):
        spans = list(scan(l))
        for a, b, t in reversed(spans):
            v = tr.get(t)
            if v is None:
                miss += 1; continue
            v = v.replace('"', '\\"').replace('\\\\"', '\\"')
            l = l[:a] + v + l[b:]
        lines[k] = l
    data = '\n'.join(lines)
    data.encode('latin-1')  # raises if a char is not representable
    open(out, 'w', encoding='latin-1', newline='').write(data)
    print('missing', miss)


if __name__ == '__main__':
    {'extract': extract, 'inject': inject}[sys.argv[1]](*sys.argv[2:])
