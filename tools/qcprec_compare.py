#!/usr/bin/env python3
"""P2286: the definitive QuakeC precedence check. Compiles cl/sv/m progs twice with the build's fteqcc, once as
normal and once with -Fcpriority (C operator priority), and names every function whose code differs: each has an
expression whose meaning depends on QC's priority (`x = a && b` stores a; `a && b ? x : y` is `a && (b ? x : y)`;
`a || b && c` is `(a || b) && c`; & | ^ bind like * /). Clean = 0 functions differ. Exit 1 if any do.
Compiles in a temporary copy of src/ (the .src files write ../ftesurf/*.dat). Needs ~1 GB of temp space.
Usage: qcprec_compare.py --fteqcc PATH [--src src]"""
import argparse, hashlib, os, re, shutil, subprocess, sys, tempfile

HEAD = re.compile(r'^(\S.*?)\s=\s*asm\s*$')

def funcs(path):
    out, name, h = {}, None, None
    with open(path, errors='replace') as f:
        for line in f:
            m = HEAD.match(line)
            if m:
                name, h = m.group(1), hashlib.sha1(); continue
            if name is None: continue
            if line.startswith('}'):
                out[name] = h.hexdigest(); name = None; continue
            h.update(re.sub(r'/\*\d+\*/', '', line).encode())
    return out

def compile_asm(fteqcc, srcdir, src, cpri, dest):
    args = [fteqcc, '-max_strings', '4194304', '-srcfile', src, '-Fwasm']
    if src == 'cl_progs.src': args.append('-Fomitarraydefs')
    if cpri: args.append('-Fcpriority')
    r = subprocess.run(args, cwd=srcdir, capture_output=True, text=True, errors='replace')
    if r.returncode != 0:
        sys.exit(f'{src}{" -Fcpriority" if cpri else ""}: fteqcc failed\n{r.stdout[-2000:]}{r.stderr[-2000:]}')
    shutil.move(os.path.join(srcdir, 'qc.asm'), dest)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fteqcc', required=True)
    ap.add_argument('--src', default='src')
    a = ap.parse_args()
    fteqcc = os.path.abspath(a.fteqcc)
    bad = 0
    with tempfile.TemporaryDirectory(prefix='qcprec-') as tmp:
        srcdir = os.path.join(tmp, 'src')
        shutil.copytree(a.src, srcdir)
        os.makedirs(os.path.join(tmp, 'ftesurf'), exist_ok=True)
        for src in ('cl_progs.src', 'sv_progs.src', 'm_progs.src'):
            qa, ca = os.path.join(tmp, 'qc.asm'), os.path.join(tmp, 'c.asm')
            compile_asm(fteqcc, srcdir, src, False, qa)
            compile_asm(fteqcc, srcdir, src, True, ca)
            fq, fc = funcs(qa), funcs(ca)
            os.remove(qa); os.remove(ca)
            diff = sorted(n for n in fq if fq[n] != fc.get(n))
            print(f'{src}: {len(fq)} functions, {len(diff)} differ')
            for n in diff: print(f'  {n}')
            bad += len(diff)
    return 1 if bad else 0

if __name__ == '__main__':
    sys.exit(main())
