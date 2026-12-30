# Jigsaw engine specification

Enough detail for another implementation (such as the web app) to produce the same puzzles and read the same saves.
`vectors.json` holds expected results; `scripts/check_vectors.py` is a second implementation written from this text.
All real numbers are IEEE 754 doubles. Only `+ - * /` and square root are used.

## Board space

- The picture has aspect `A` (width / height), width `1000 * sqrt(A)`, height `1000 / sqrt(A)`. The origin is top left and y points down.
- Pieces are numbered row by row from 0. A piece's *home* is the centre of its cell.

## Random numbers

sfc32, on unsigned 32-bit integers. State: `a = seed`, `b = 0x9E3779B9`, `c = 0x243F6A88`, `n = 1`. Each draw:

    t = a + b + n;  n = n + 1;  a = b ^ (b >> 9);  b = c + (c << 3);  c = rotl(c, 21) + t;  result = t

Discard the first 12 draws. Then:

- `jitter(x)` = `(draw / 2^32 * 2 - 1) * x`
- `index(n)` = `draw mod n`
- `shuffle`: for `i` from last down to 1, swap items `i` and `index(i + 1)`

## Grid

For a requested count `N`, try columns from 2 to `max(2, floor(N / 2))`, and for each, rows `floor(N / columns)` then that plus 1, skipping rows below 2.
With `cell = A * rows / columns`, the score is `max(cell, 1 / cell) - 1 + 2 * |columns * rows - N| / N`. The first lowest score wins.

## Cut

Draw from `Random(seed)` in this order.

1. **Corners**, row by row including the border. Style `irregular` moves each corner that is not on the border by `jitter(0.05) * cellWidth` in x, then `jitter(0.05) * cellHeight` in y. Style `classic` draws nothing.
2. **Horizontal sides**, row by row, left to right; then **vertical sides**, row by row, top to bottom.
   - A border side is one straight curve with its control points at one and two thirds. It draws nothing.
   - An inner side draws, in this order: direction `s` (`+1` if the draw is even, else `-1`), knob type `index(5)`, then the nine values below.

Lengths are in units of `u = min(cellWidth, cellHeight)`; `L` is the length of the side.

| Knob type | half width `hw` | height `hh` | neck `hn` | roundness `hk` |
|---|---|---|---|---|
| 0 round | 0.115 | 0.235 | 0.52 | 0.58 |
| 1 wide | 0.150 | 0.205 | 0.50 | 0.72 |
| 2 slim | 0.085 | 0.250 | 0.62 | 0.62 |
| 3 pointed | 0.120 | 0.265 | 0.46 | 0.34 |
| 4 large | 0.140 | 0.270 | 0.58 | 0.60 |

| Variation | classic | irregular |
|---|---|---|
| `position` | 0.15 | 0.17 |
| `size` | 0.12 | 0.18 |
| `asymmetry` | 0.2 | 0.32 |
| `roundness` | 0.08 | 0.12 |
| `lean` | 0.035 | 0.05 |
| `bow` | 0.05 | 0.08 |
| `room` | 0.25 | 0.27 |

    c = (0.5 + jitter(position)) * L
    w = hw * (1 + jitter(size)) * u
    a = jitter(asymmetry);  left = w * (1 + a);  right = w * (1 - a)
    n = w * hn * (1 + jitter(size))
    h = hh * (1 + jitter(size)) * u
    k = hk + jitter(roundness)
    lean = jitter(lean) * u;  bow1 = jitter(bow) * u;  bow2 = jitter(bow) * u
    room = min(room * u + max(left, right) + |lean|, L / 2);  c = clamp(c, room, L - room)

    A = c - n + 0.3 * lean;  B = c + n + 0.3 * lean;  T = c + lean;  F = T - left;  G = T + right
    p = 0.3 * h;  q = 0.66 * h;  r = q - p;  e = q + k * (h - q)

An inner side from P to Q is six cubic Bézier curves. With `d = (Q - P) / L`, the local point `(l, v)` is `P + d * l + (-d.y, d.x) * s * v`. Control points and ends, after the start `(0, 0)`:

    (A / 2, bow1)      (A, -0.12h)            (A, p)
    (A, p + 0.35r)     (F, q - 0.55r)         (F, q)
    (F, e)             (T - k * left, h)      (T, h)
    (T + k * right, h) (G, e)                 (G, q)
    (G, q - 0.55r)     (B, p + 0.35r)         (B, p)
    (B, -0.12h)        ((B + L) / 2, bow2)    Q

A piece's outline is top side, right side, bottom side reversed, left side reversed.

## Rules

- A new game draws from `Random(seed xor 0x5A5A5A5A)`: shuffle all pieces into the tray, then, if rotation is on, one `index(4)` of quarter turns per piece in tray order.
- A loose group holds pieces with one shared `offset` and `quarterTurns`. A home-space point `p` is shown at `turn(p, quarterTurns) + offset`; one turn maps `(x, y)` to `(-y, x)`, clockwise on screen.
- Snap distance is `0.24 * min(cellWidth, cellHeight)`.
- A loose group *holds* when it is unrotated, `|offset|` is within the snap distance, and it contains a corner piece or a neighbour of a locked piece. A piece that lies right but touches nothing must not react.
- When a group is dropped, repeat:
  1. If it holds, its pieces lock into the picture. Then every other group that now holds locks too, until none is left. Stop.
  2. Otherwise find the closest loose group with equal turns, offset within the snap distance, and at least one neighbouring piece. The dropped group takes that group's offset and absorbs it. If there is none, stop.
- A piece placed by a hint locks in any case.
- The table is what the fitted view shows clear of the tray and the controls. After a drop, and when the screen changes or a save is opened, loose groups are arranged; a group held by a finger stays where it is:
  1. A group whose middle (the mean position of its pieces) lies outside the table (by more than 1e-6) moves to the nearest point of it. If the middle of another group is within 0.45 times the smaller cell side of that point, it takes the first free point in growing squares around it, in steps of half that side.
  2. Groups are ordered by size, larger ones below smaller ones; equal ones keep their order.
- The puzzle is complete when every piece is locked, or when one loose group holds them all.

## Daily picture

`day` counts from 1 January 2001 (day 0). The cut seed is `day xor 0xDA110000`.

The device remembers the day and picture of the last choice, the day each picture was last shown, and which pictures existed at the very first choice (`known`). While the day is the same and the picture still exists, the choice stays. Otherwise take the first of these groups that is not empty, in catalog order, and pick entry `index(count)` of `Random(seed)` with any random seed:

1. never shown and not `known`, that is, added later
2. never shown and not finished by the player
3. never shown

If all were shown, take the one shown longest ago.

The apps plan the pictures of the coming days in the same order, so that they can be downloaded in advance. Planned pictures keep their place, except that new ones go first and finished ones give way to unfinished ones. `dailyQueues` in `vectors.json` has the expected results; the first day is chosen as above and then the plan is filled with the same seed.

## Save format

JSON, version 2 (version 1 had other piece shapes). Shapes are never stored, since the seed reproduces them.

| Key | Value |
|---|---|
| `version` | 2; reject anything else |
| `picture` | Catalog id, or an id of an imported picture |
| `grid` | `columns`, `rows`, `aspect` |
| `style`, `seed`, `rotates` | Cut and options |
| `locked` | Pieces already in place, ascending |
| `groups` | Loose groups, bottom to top: `id`, `pieces`, `offset` {`x`, `y`}, `quarterTurns` |
| `trays` | One list holding the tray's list of {`piece`, `quarterTurns`}. Earlier saves have up to four lists; join them |
| `hintsUsed`, `moves`, `elapsedSeconds`, `nextGroupID` | Counters |

Every piece appears exactly once across `locked`, `groups` and `trays`; reject the save otherwise.
