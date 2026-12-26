class_name BoardGeometry
extends RefCounted

## Adaptive rectangular perimeter: 40 equal square tiles.
## 2*(cols+rows)-4 = 40  =>  cols+rows = 22.
## Choose cols/rows maximising tile size inside the available rect
## (safe area below the top panel), e.g. 15x7 wide, 13x9 near 4:3.

const TILE_COUNT := 40
const SIDE_SUM := 22
const MIN_SIDE := 3

static func choose(avail: Vector2) -> Dictionary:
	var best_cols := 11
	var best_rows := 11
	var best_tile := 0.0
	for cols in range(MIN_SIDE, SIDE_SUM - MIN_SIDE + 1):
		var rows := SIDE_SUM - cols
		var tile := minf(avail.x / float(cols), avail.y / float(rows))
		if tile > best_tile + 0.001:
			best_tile = tile
			best_cols = cols
			best_rows = rows
	return {
		"cols": best_cols,
		"rows": best_rows,
		"tile": best_tile,
		"size": Vector2(best_tile * float(best_cols), best_tile * float(best_rows)),
	}

static func grid_position(index: int, cols: int, rows: int) -> Vector2i:
	# Start at bottom-right, go left along the bottom, up the left side,
	# right along the top, down the right side (legacy direction).
	var i := posmod(index, TILE_COUNT)
	if i < cols:
		return Vector2i(cols - 1 - i, rows - 1)
	i -= cols
	if i < rows - 1:
		return Vector2i(0, rows - 2 - i)
	i -= rows - 1
	if i < cols - 1:
		return Vector2i(1 + i, 0)
	i -= cols - 1
	return Vector2i(cols - 1, 1 + i)

static func tile_rect(index: int, cols: int, rows: int, tile: float, origin: Vector2, inset: float = 1.0) -> Rect2:
	var cell := grid_position(index, cols, rows)
	return Rect2(origin + Vector2(float(cell.x), float(cell.y)) * tile + Vector2(inset, inset),
		Vector2(tile, tile) - Vector2(inset, inset) * 2.0)

static func hub_rect(cols: int, rows: int, tile: float, origin: Vector2, gap: float = 4.0) -> Rect2:
	return Rect2(origin + Vector2(tile + gap, tile + gap),
		Vector2(maxf(tile * float(cols - 2) - gap * 2.0, 40.0),
			maxf(tile * float(rows - 2) - gap * 2.0, 40.0)))
