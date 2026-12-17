#!/usr/bin/env python3
"""Reference autocorrect for the keyboard, and its measurement on a real typing test.

The model: a typed word is the intended word plus touch noise. Each typed letter costs by how far its key is from the
intended letter's key (a hidden letter sits on its parent key, so typing the parent costs almost nothing), plus a
penalty per missing or extra letter, minus how common the intended word is. On space, the cheapest dictionary word
replaces the typed word when it beats the typed word clearly.

usage: autocorrect.py eval test.json result.md layout.json   # word accuracy before/after on a typing test
       autocorrect.py fix layout.json WORD...                  # try words by hand
"""
import json, math, re, sys, difflib, time, os

HERE = os.path.dirname(os.path.abspath(__file__))
SIGMA = float(os.environ.get("AC_SIGMA", 0.6))       # touch noise, in key widths
INDEL = float(os.environ.get("AC_INDEL", 4.0))        # cost of one missing or extra letter
PARENT = 0.4        # typed the parent key of a hidden letter
FREQ_W = 1.0        # weight of -log(word frequency)
MARGIN = float(os.environ.get("AC_MARGIN", 2.0))       # a correction must beat the typed word by this much
TOP = 30000         # dictionary size


def geometry(L):
    pos, parent = {}, {}
    rows = L['letters']
    for r, row in enumerate(rows):
        if r < 2:
            off = (10 - len(row)) / 2
            for i, k in enumerate(row): pos[k['k']] = (off + i + 0.5, r)
        else:  # row 3 sits between shift and backspace, keys at the 10-key width, centred
            off = (10 - len(row)) / 2
            for i, k in enumerate(row): pos[k['k']] = (off + i + 0.5, r)
    for row in rows:
        for k in row:
            for x in k.get('long', []):
                parent.setdefault(x, k['k'])
    return pos, parent


class Corrector:
    def __init__(self, L, words):
        self.pos, self.parent = geometry(L)
        total = sum(n for _, n in words)
        self.cost = {w: -math.log(n / total) for w, n in words}
        self.bylen = {}
        for w in self.cost: self.bylen.setdefault(len(w), []).append(w)
        self.sub = {}
        letters = set(self.pos) | set(self.parent)
        for x in letters:          # typed
            for y in letters:      # intended
                self.sub[x, y] = self._sub(x, y)

    def key(self, ch):  # where the finger goes for this letter
        return self.pos.get(ch) or self.pos.get(self.parent.get(ch, ''))

    def _sub(self, x, y):
        if x == y: return 0.0
        if self.parent.get(y) == x: return PARENT
        a, b = self.key(x), self.key(y)
        if not a or not b: return INDEL + 2
        d2 = (a[0] - b[0]) ** 2 + ((a[1] - b[1]) * 1.1) ** 2
        return min(INDEL + 2, 1.0 + d2 / (2 * SIGMA ** 2))

    def dist(self, t, w, limit):
        prev = [j * INDEL for j in range(len(w) + 1)]
        for i in range(1, len(t) + 1):
            cur = [i * INDEL] + [0.0] * len(w)
            best = cur[0]
            for j in range(1, len(w) + 1):
                c = min(prev[j - 1] + self.sub.get((t[i - 1], w[j - 1]), INDEL + 2), prev[j] + INDEL, cur[j - 1] + INDEL)
                cur[j] = c
                if c < best: best = c
            if best > limit: return limit + 1
            prev = cur
        return prev[-1]

    def fix(self, typed):
        t = typed.lower()
        if not t or not all(c in self.sub_letters for c in t): return typed
        own = self.cost.get(t, 99) * FREQ_W
        best, bw = own - MARGIN, None
        for n in (len(t) - 1, len(t), len(t) + 1):
            for w in self.bylen.get(n, ()):
                f = self.cost[w] * FREQ_W
                if f >= best: continue
                d = self.dist(t, w, best - f)
                if d + f < best: best, bw = d + f, w
        if bw is None or bw == t: return typed
        return bw[0].upper() + bw[1:] if typed[0].isupper() else bw

    @property
    def sub_letters(self):
        return {x for x, _ in self.sub}


def load(layout_path):
    L = json.load(open(layout_path))
    words = [x for x in json.load(open(os.path.join(HERE, '..', 'spec', 'wordfreq.json')))['words'] if re.fullmatch('[а-яёөү]+', x[0])][:TOP]
    return Corrector(L, [(w, n) for w, n in words])


def parse_result(raw):
    LAT = str.maketrans('ТтАаВвСсЕеОоРрх', 'TtAaBbCcEeOoPpx')
    parts, cur = {}, None
    for line in raw.splitlines():
        m = re.match(r'^\s*([TТ][1-5][a-cаbвсc]?)\s*(.*)$', line)
        if m:
            cur = m.group(1).translate(LAT).replace('B', 'b')
            cur = cur[0] + cur[1] + (cur[2:].lower() if len(cur) > 2 else '')
            parts[cur] = m.group(2).strip()
        elif cur and line.strip():
            parts[cur] = (parts[cur] + ' ' + line.strip()).strip()
    return parts


def evaluate(test_path, result_path, layout_path):
    c = load(layout_path)
    test = {s['id']: s['text'] for s in json.load(open(test_path))['sections']}
    parts = parse_result(open(result_path, encoding='utf-8').read())
    words = lambda s: re.findall(r'[а-яёөү]+', s.lower())
    n = ok0 = ok1 = broke = fixed = 0
    t0 = time.time()
    for sid, ref in test.items():
        if sid not in parts: continue
        a, b = words(ref), words(parts[sid])
        for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
            if op not in ('equal', 'replace') or i2 - i1 != j2 - j1: continue
            for x, y in zip(a[i1:i2], b[j1:j2]):
                z = c.fix(y)
                n += 1; ok0 += x == y; ok1 += x == z
                broke += x == y and z != y; fixed += x != y and z == x
    ms = (time.time() - t0) * 1000 / max(1, n)
    print(f'words compared: {n}\nright as typed: {ok0} ({ok0 / n:.0%})\nright after autocorrect: {ok1} ({ok1 / n:.0%})'
          f'\nfixed: {fixed}, broken (right word changed): {broke}\n{ms:.1f} ms per word (Python)')


if __name__ == '__main__':
    if sys.argv[1] == 'eval': evaluate(*sys.argv[2:5])
    else:
        c = load(sys.argv[2])
        for w in sys.argv[3:]: print(w, '→', c.fix(w))
