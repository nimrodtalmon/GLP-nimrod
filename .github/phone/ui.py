"""Find a node of a uiautomator dump by its text or content-desc and print its centre, "x y"; nothing where none.

python3 ui.py DUMP LABEL     the first node whose text or content-desc is LABEL (its first line), else one that holds it
python3 ui.py DUMP --list    every label in the dump, one a line
"""
import re
import sys
import xml.etree.ElementTree as ET


def nodes(path):
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return []
    out = []
    for n in root.iter('node'):
        b = re.findall(r'\d+', n.get('bounds', ''))
        if len(b) != 4:
            continue
        x0, y0, x1, y1 = map(int, b)
        for label in (n.get('text') or '', n.get('content-desc') or ''):
            if label.strip():
                out.append((label.strip(), (x0 + x1) // 2, (y0 + y1) // 2, n.get('clickable') == 'true'))
    return out


def main():
    path, want = sys.argv[1], sys.argv[2]
    ns = nodes(path)
    if want == '--list':
        for label, x, y, c in ns:
            print(f'{x} {y} {"C" if c else "-"} {label!r}')
        return
    only = want.startswith('=')
    want = want.lstrip('=')
    exact = [n for n in ns if n[0] == want or n[0].split('\n')[0] == want]
    held = [] if only else [n for n in ns if want in n[0]]
    for group in (exact, held):
        if group:
            _, x, y, _ = group[0]
            print(x, y)
            return


main()
