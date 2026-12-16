"""Find what is on the screen by its words, in the app's log (the SEMANTICS build, lib/semantics_log.dart: lines
`[ui N] X Y LABEL`, then `[ui N end]`), and print its centre, "X Y"; nothing where it is not there.

python3 ui.py LOG LABEL     LABEL as a whole label, else as part of one; "=LABEL": only as a whole label
python3 ui.py LOG --list    every label on the latest screen, one a line
"""
import re
import sys


def latest(path):
    try:
        text = open(path, errors='replace').read()
    except OSError:
        return []
    ends = re.findall(r'\[ui (\d+) end\]', text)
    if not ends:
        return []
    n = ends[-1]
    out = []
    for m in re.finditer(r'\[ui ' + n + r'\] (-?\d+) (-?\d+) (.*)', text):
        out.append((m.group(3).strip(), int(m.group(1)), int(m.group(2))))
    return out


def main():
    path, want = sys.argv[1], sys.argv[2]
    ns = latest(path)
    if want == '--list':
        for label, x, y in ns:
            print(x, y, label)
        return
    only = want.startswith('=')
    want = want.lstrip('=')
    exact = [n for n in ns if n[0] == want]
    held = [] if only else [n for n in ns if want in n[0]]
    for group in (exact, held):
        if group:
            _, x, y = group[0]
            print(x, y)
            return


main()
