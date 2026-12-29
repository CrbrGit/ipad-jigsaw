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

1. **Corners**, row by row including the border. Style `irregular` moves each corner that is not on the border by `jitter(0.09) * cellWidth` in x, then `jitter(0.09) * cellHeight` in y. Style `classic` draws nothing.
2. **Horizontal sides**, row by row, left to right; then **vertical sides**, row by row, top to bottom.
   - A border side is one straight curve with its control points at one and two thirds. It draws nothing.
   - An inner side draws: direction (`+1` if the draw is even, else `-1`), `t`, then `a b c d e`.

| | classic | irregular |
|---|---|---|
| `t` | `0.1 + jitter(0.004)` | `0.095 + jitter(0.012)` |
| `a` to `e` | `jitter(0.025)` | `jitter(0.045)` |

An inner side from P to Q is three cubic Bézier curves. In local coordinates `(l, w)`, with D = Q - P, a point is `P + D * l + (-D.y, D.x) * direction * w`:

    (0, 0)
    (0.2, a)                 (0.5 + b + d, -t + c)      (0.5 - t + b, t + c)
    (0.5 - 2t + b - d, 3t + c)  (0.5 + 2t + b - d, 3t + c)  (0.5 + t + b, t + c)
    (0.5 + b + d, -t + c)    (0.8, e)                   (1, 0)

A piece's outline is top side, right side, bottom side reversed, left side reversed.

## Rules

- A new game draws from `Random(seed xor 0x5A5A5A5A)`: shuffle all pieces into tray 0, then, if rotation is on, one `index(4)` of quarter turns per piece in tray order.
- A loose group holds pieces with one shared `offset` and `quarterTurns`. A home-space point `p` is shown at `turn(p, quarterTurns) + offset`; one turn maps `(x, y)` to `(-y, x)`, clockwise on screen.
- Snap distance is `0.24 * min(cellWidth, cellHeight)`. When a group is dropped, repeat:
  1. If it is unrotated and `|offset|` is within the snap distance, its pieces lock into the picture. Stop.
  2. Otherwise find the closest loose group with equal turns, offset within the snap distance, and at least one neighbouring piece. The dropped group takes that group's offset and absorbs it. If there is none, stop.
- The puzzle is complete when every piece is locked, or when one loose group holds them all.

## Daily picture

`day` counts from 1 January 2001 (day 0). Shuffle picture indexes `0..<count` with `Random(floor(day / count))` and take entry `day mod count`. The cut seed is `day xor 0xDA110000`.

## Save format

JSON, version 1. Shapes are never stored, since the seed reproduces them.

| Key | Value |
|---|---|
| `version` | 1; reject anything else |
| `picture` | Catalog id, or an id of an imported picture |
| `grid` | `columns`, `rows`, `aspect` |
| `style`, `seed`, `rotates` | Cut and options |
| `locked` | Pieces already in place, ascending |
| `groups` | Loose groups, bottom to top: `id`, `pieces`, `offset` {`x`, `y`}, `quarterTurns` |
| `trays` | Four lists of {`piece`, `quarterTurns`}; the first is the main tray |
| `hintsUsed`, `moves`, `elapsedSeconds`, `nextGroupID` | Counters |

Every piece appears exactly once across `locked`, `groups` and `trays`; reject the save otherwise.

## Credit

The knob shape follows the well-known three-curve template popularised by Draradech's jigsaw generator.
