#!/usr/bin/env python3
"""Independent check of shared/vectors.json, written from shared/SPEC.md rather than from the Swift code.

If this passes, the spec is precise enough for another implementation to produce identical puzzles.
"""
import datetime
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


KNOBS = [(0.115, 0.235, 0.52, 0.58), (0.150, 0.205, 0.50, 0.72), (0.085, 0.250, 0.62, 0.62),
         (0.120, 0.265, 0.46, 0.34), (0.140, 0.270, 0.58, 0.60)]
VARIATION = {"classic": (0.15, 0.12, 0.2, 0.08, 0.035, 0.05, 0.25),
             "irregular": (0.17, 0.18, 0.32, 0.12, 0.05, 0.08, 0.27)}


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
                x += rnd.jitter(0.05) * cw
                y += rnd.jitter(0.05) * ch
            corner[r, c] = (x, y)

    def side(p, q, border):
        dx, dy = q[0] - p[0], q[1] - p[1]
        if border:
            return [p, (p[0] + dx / 3, p[1] + dy / 3), (q[0] - dx / 3, q[1] - dy / 3), q]
        sign = 1 if rnd.u32() & 1 == 0 else -1
        hw, hh, hn, hk = KNOBS[rnd.u32() % 5]
        position, size, asymmetry, roundness, lean, bow, room = VARIATION[style]
        u = min(cw, ch)
        length = math.sqrt(dx * dx + dy * dy)
        dx, dy = dx / length, dy / length
        c = (0.5 + rnd.jitter(position)) * length
        w = hw * (1 + rnd.jitter(size)) * u
        a = rnd.jitter(asymmetry)
        left, right = w * (1 + a), w * (1 - a)
        n = w * hn * (1 + rnd.jitter(size))
        h = hh * (1 + rnd.jitter(size)) * u
        k = hk + rnd.jitter(roundness)
        lean, bow1, bow2 = (rnd.jitter(x) * u for x in (lean, bow, bow))
        room = min(room * u + max(left, right) + abs(lean), length / 2)
        c = min(max(c, room), length - room)
        A, B, T = c - n + 0.3 * lean, c + n + 0.3 * lean, c + lean
        F, G = T - left, T + right
        p_, q_ = 0.3 * h, 0.66 * h
        r_ = q_ - p_
        e_ = q_ + k * (h - q_)
        local = [(A / 2, bow1), (A, -0.12 * h), (A, p_), (A, p_ + 0.35 * r_), (F, q_ - 0.55 * r_), (F, q_),
                 (F, e_), (T - k * left, h), (T, h), (T + k * right, h), (G, e_), (G, q_),
                 (G, q_ - 0.55 * r_), (B, p_ + 0.35 * r_), (B, p_), (B, -0.12 * h), ((B + length) / 2, bow2)]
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
        number = (datetime.date(case["year"], case["month"], case["day"]) - datetime.date(2001, 1, 1)).days
        assert (number, number ^ 0xDA110000) == (case["dayNumber"], case["seed"]), case
    known, shown = set(data["dailyChoices"][0]["pictures"]), {}
    for case in data["dailyChoices"]:
        waiting = [p for p in case["pictures"] if p not in shown]
        group = [p for p in waiting if p not in known] or [p for p in waiting if p not in case["finished"]] or waiting
        picture = group[Random(case["seed"]).u32() % len(group)] if group else min(case["pictures"], key=shown.get)
        assert picture == case["picture"], case
        shown[picture] = case["day"]
    print("vectors.json matches the independent implementation")


if __name__ == "__main__":
    sys.exit(main())
