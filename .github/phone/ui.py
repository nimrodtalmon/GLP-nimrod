"""Find what is on the screen by its words, in the app's log (the SEMANTICS build, lib/semantics_log.dart: lines
`[ui N] X Y LABEL`, then `[ui N end]`), and print its centre, "X Y"; nothing where it is not there.

python3 ui.py LOG LABEL     LABEL as a whole label, else as part of one; "=LABEL": only as a whole label
python3 ui.py LOG --list    every label on the latest screen, one a line
python3 ui.py LOG --e2e4    the centres of e2 and e4 on a chess board with white below, "X1 Y1 X2 Y2": the white
                            pawns are the lowest row of eight like pieces, e2 its fifth, e4 two squares above it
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
    if want == '--e2e4':
        rows = {}
        for label, x, y in ns:
            if len(label) <= 2:
                rows.setdefault((y, label), []).append(x)
        pawns = [(y, sorted(xs)) for (y, label), xs in rows.items() if len(xs) == 8]
        if pawns:
            y, xs = max(pawns)
            sq = (xs[-1] - xs[0]) / 7
            print(xs[4], y, xs[4], round(y - 2 * sq))
        return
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
