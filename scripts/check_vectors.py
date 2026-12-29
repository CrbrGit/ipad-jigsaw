#!/usr/bin/env python3
"""Independent check of shared/vectors.json, written from shared/SPEC.md rather than from the Swift code.

If this passes, the spec is precise enough for another implementation to produce identical puzzles.
"""
import json
import math
import pathlib
import sys

M = 0xFFFFFFFF


class Random:
    def __init__(self, seed):
        self.a, self.b, self.c, self.n = seed, 0x9E3779B9, 0x243F6A88, 1
        for _ in range(12):
            self.u32()

    def u32(self):
        t = (self.a + self.b + self.n) & M
        self.n = (self.n + 1) & M
        self.a = self.b ^ (self.b >> 9)
        self.b = (self.c + (self.c << 3)) & M
        self.c = ((((self.c << 21) & M) | (self.c >> 11)) + t) & M
        return t

    def jitter(self, amount):
        return (self.u32() / 2**32 * 2 - 1) * amount

    def shuffled(self, items):
        items = list(items)
        for i in range(len(items) - 1, 0, -1):
            j = self.u32() % (i + 1)
            items[i], items[j] = items[j], items[i]
        return items


def grid(count, aspect):
    best = None
    for columns in range(2, max(2, count // 2) + 1):
        for rows in (count // columns, count // columns + 1):
            if rows < 2:
                continue
            cell = aspect * rows / columns
            score = max(cell, 1 / cell) - 1 + 2 * abs(columns * rows - count) / count
            if best is None or score < best[0]:
                best = (score, columns, rows)
    return best[1:]


def cut(columns, rows, aspect, style, seed):
    rnd = Random(seed)
    classic = style == "classic"
    cw = 1000 * math.sqrt(aspect) / columns
    ch = 1000 / math.sqrt(aspect) / rows
    corner = {}
    for r in range(rows + 1):
        for c in range(columns + 1):
            x, y = c * cw, r * ch
            if not classic and 0 < r < rows and 0 < c < columns:
                x += rnd.jitter(0.09) * cw
                y += rnd.jitter(0.09) * ch
            corner[r, c] = (x, y)

    def side(p, q, border):
        dx, dy = q[0] - p[0], q[1] - p[1]
        if border:
            return [p, (p[0] + dx / 3, p[1] + dy / 3), (q[0] - dx / 3, q[1] - dy / 3), q]
        sign = 1 if rnd.u32() & 1 == 0 else -1
        t = 0.1 + rnd.jitter(0.004) if classic else 0.095 + rnd.jitter(0.012)
        a, b, c, d, e = (rnd.jitter(0.025 if classic else 0.045) for _ in range(5))
        local = [(0.2, a), (0.5 + b + d, -t + c), (0.5 - t + b, t + c),
                 (0.5 - 2 * t + b - d, 3 * t + c), (0.5 + 2 * t + b - d, 3 * t + c), (0.5 + t + b, t + c),
                 (0.5 + b + d, -t + c), (0.8, e)]
        return [p] + [(p[0] + dx * l - dy * sign * w, p[1] + dy * l + dx * sign * w) for l, w in local] + [q]

    h = {(r, c): side(corner[r, c], corner[r, c + 1], r in (0, rows)) for r in range(rows + 1) for c in range(columns)}
    v = {(r, c): side(corner[r, c], corner[r + 1, c], c in (0, columns)) for r in range(rows) for c in range(columns + 1)}
    return [h[r, c] + v[r, c + 1][1:] + h[r + 1, c][::-1][1:] + v[r, c][::-1][1:]
            for r in range(rows) for c in range(columns)]


def main():
    path = pathlib.Path(__file__).resolve().parent.parent / "shared" / "vectors.json"
    data = json.loads(path.read_text())
    for case in data["random"]:
        rnd = Random(case["seed"])
        assert [rnd.u32() for _ in case["values"]] == case["values"], case["seed"]
    for case in data["grids"]:
        assert grid(case["pieceCount"], case["aspect"]) == (case["columns"], case["rows"]), case
    for case in data["cuts"]:
        g = case["grid"]
        mine = cut(g["columns"], g["rows"], g["aspect"], case["style"], case["seed"])
        assert len(mine) == len(case["outlines"])
        for i, (points, outline) in enumerate(zip(mine, case["outlines"])):
            theirs = [outline["start"]] + [p for s in outline["curves"] for p in (s["control1"], s["control2"], s["end"])]
            assert len(points) == len(theirs)
            worst = max(math.hypot(a[0] - b["x"], a[1] - b["y"]) for a, b in zip(points, theirs))
            assert worst < 1e-6, (case["style"], i, worst)
    for case in data["newGames"]:
        rnd = Random(case["seed"] ^ 0x5A5A5A5A)
        order = rnd.shuffled(range(case["grid"]["columns"] * case["grid"]["rows"]))
        tray = [{"piece": p, "quarterTurns": rnd.u32() % 4 if case["rotates"] else 0} for p in order]
        assert tray == case["tray"], case["rotates"]
    for case in data["daily"]:
        rnd = Random(case["dayNumber"] // case["count"])
        assert rnd.shuffled(range(case["count"]))[case["dayNumber"] % case["count"]] == case["index"], case
    print("vectors.json matches the independent implementation")


if __name__ == "__main__":
    sys.exit(main())
