#!/usr/bin/env python3
"""P2286: flag QuakeC expressions whose fteqcc parse differs from C's (checked in fteqcc -Fwasm, 12 Dec 2026):
  T1  an assignment (= += |= ...) with && or || later at the same depth, before any ?: stores only what is left of it
  T2  && or || followed by ?: at the same depth: `a && b ? x : y` is `a && (b ? x : y)`
  T3  || followed by && at the same depth: `a || b && c` is `(a || b) && c`
Local/typed declarations (`local float q = a && b;`) parse correctly and are not T1.
Usage: qcprec.py <file-or-dir>...   Prints file:line kind  text; exit 1 if anything is flagged.
Fast, but a line scanner: tools/qcprec_compare.py is the definitive check (the compiler's own parse).
Fix a hit by bracketing what was meant: `x = (a && b);`, `(a && b) ? x : y`, `a || (b && c)`."""
import os, re, sys

TOKEN = re.compile(r'''
    (?P<ws>\s+) | (?P<lc>//[^\n]*) | (?P<bc>/\*.*?\*/) |
    (?P<str>"(?:\\.|[^"\\])*") | (?P<chr>'(?:\\.|[^'\\])*') |
    (?P<op><<=|>>=|&&|\|\||==|!=|<=|>=|\+=|-=|\*=|/=|%=|&=|\|=|\^=|\+\+|--|->|::|[-+*/%&|^!~<>=?:;,(){}\[\].#@$]) |
    (?P<word>[A-Za-z_][A-Za-z0-9_]*|\d+\.?\d*[a-zA-Z]*|\.\d+)
''', re.S | re.X)
ASSIGN = {'=', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '<<=', '>>='}
DECL = {'local', 'float', 'vector', 'string', 'entity', 'int', 'integer', 'var', 'const', 'static', 'nosave', 'void', 'bool', 'uint', '__int', 'float*'}

def tokens(text):
    line, pos = 1, 0
    for m in TOKEN.finditer(text):
        if m.start() != pos:   # skip anything unrecognised
            line += text.count('\n', pos, m.start())
        k = m.lastgroup; v = m.group(k)
        if k not in ('ws', 'lc', 'bc'):
            yield v, line
        line += v.count('\n'); pos = m.end()

def scan(path):
    text = open(path, encoding='utf-8', errors='replace').read()
    # preprocessor lines are not expressions
    text = re.sub(r'(?m)^[ \t]*#.*$', lambda m: ' ' * len(m.group(0)), text)
    lines = text.split('\n')
    out = []
    stack = [[]]          # one segment (list of (tok,line)) per open bracket depth
    def check(seg):
        toks = [t for t, _ in seg]
        if not toks: return
        first_line = seg[0][1]
        # T1
        for i, t in enumerate(toks):
            if t in ASSIGN:
                if toks[0] in DECL: break
                for t2 in toks[i + 1:]:   # && inside a ternary's branches parses as a whole expression
                    if t2 == '?': break
                    if t2 in ('&&', '||'):
                        out.append((seg[i][1], 'T1')); break
                break
        # T2 / T3 per run between , ; (segments are already split on those)
        seen_logic = seen_or = False
        for t, ln in seg:
            if t in ('&&', '||'):
                if t == '&&' and seen_or: out.append((ln, 'T3'))
                seen_logic = True
                if t == '||': seen_or = True
            elif t == '?' and seen_logic:
                out.append((ln, 'T2')); seen_logic = seen_or = False
            elif t == ':':
                seen_logic = seen_or = False
    for t, ln in tokens(text):
        if t in ('(', '['):
            stack[-1].append(('<grp>', ln)); stack.append([])
        elif t in (')', ']'):
            if len(stack) > 1: check(stack.pop())
        elif t in (';', ',', '{', '}'):
            check(stack[-1]); stack[-1] = []
            if t in ('{', '}'):
                while len(stack) > 1: check(stack.pop())
        else:
            stack[-1].append((t, ln))
    check(stack[-1])
    res = []
    for ln, kind in sorted(set(out)):
        res.append((path, ln, kind, lines[ln - 1].strip() if 0 < ln <= len(lines) else ''))
    return res

def main(args):
    files = []
    for a in args:
        if os.path.isdir(a):
            for root, _, names in os.walk(a):
                files += [os.path.join(root, n) for n in names if n.endswith(('.qc', '.qh'))]
        else:
            files.append(a)
    total = 0
    for f in sorted(files):
        for path, ln, kind, txt in scan(f):
            print(f'{path}:{ln}: {kind}  {txt[:160]}'); total += 1
    print(f'# {total} flagged in {len(files)} files', file=sys.stderr)
    return 1 if total else 0

if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
