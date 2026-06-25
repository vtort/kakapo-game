# Kakapo Game — CLAUDE.md
## Project rules and hard-won GDScript lessons. Read before touching any file.

---

## Architecture

- **Sim.gd** — autoload (`Node`). All simulation state + signals. UI never mutates sim state directly, only reads it.
- **GameWorld.gd** — `extends Control` (NOT Node2D). Renders the tile map and agents via `_draw()`.
- **HUD.gd** — `extends Control` (NOT Node2D). Overlays UI, advances ticks in `_process()`.
- **Main.tscn** — root `Node` with GameWorld + HUD as children. No Main.gd logic needed.
- Scene tree: `Node (Main) → Control (GameWorld) → Control (HUD, z_index=10)`

---

## Critical GDScript 4 / Godot 4.7 gotchas (learned the hard way)

### Rendering
- **`Node2D._draw()` does NOT work on Mac M3 + GL Compatibility renderer.** Only `Control._draw()` works. Always use `extends Control` for any node that draws custom geometry.
- `CanvasLayer` has no `_draw()` method — never use it for custom drawing.
- HUD must set `mouse_filter = Control.MOUSE_FILTER_IGNORE` in `_ready()` so clicks pass through to GameWorld.
- GameWorld must set `mouse_filter = Control.MOUSE_FILTER_PASS` and use `_gui_input()` (not `_input()`) for click detection.
- `draw_rect` with `filled=true`: do NOT pass `width` or `antialiased` args — causes errors in Godot 4.7. Only `draw_rect(rect, color)` or `draw_rect(rect, color, false, width)` for outlines.

### String indexing
- `my_string[i]` returns an **int** (Unicode codepoint), NOT a character. Always use `my_string.substr(i, 1)` to get a 1-char string.

### Reserved class names
- `TileData` is a native Godot class — never use it as an inner class name. Use `KTile` or similar.
- Check https://docs.godotengine.org/en/stable/classes/ before naming any inner class.

### Variable shadowing
- Static functions that use `rng` as a local/param name will conflict with a class-level `var rng`. Rename params to `srng` or similar.
- Signal/function params named `name` shadow `Node.name` → `SHADOWED_VARIABLE_BASE_CLASS` error. Use `kname`, `pname`, etc.

### Integer division
- `int / int` produces `INTEGER_DIVISION` warning (treated as error). Always cast: `int(a / float(b))` or `a / 1.0`.

### Missing Array methods
- `Array.reduce()` does not exist in GDScript 4. Use a for loop.
- `Array.any(callable)` is unreliable. Use `x in array` or a for loop instead.

### Signals
- Signals used only via `.emit()` (no `.connect()`) get `UNUSED_SIGNAL` warning. Suppress with `@warning_ignore("unused_signal")` above the signal declaration.
- To emit a signal from a different node, define it on the Sim autoload and call `Sim.my_signal.emit(args)` from anywhere.

### Scene files (.tscn)
- Do NOT add `uid="uid://..."` manually — Godot generates these and invalid UIDs cause parse errors.
- `layout_mode = 3` + `anchors_preset = 15` + `anchor_right = 1.0` + `anchor_bottom = 1.0` = full-rect Control.

---

## Workflow rules

1. **Plan before code.** For any new feature: propose the approach first, get confirmation, then implement.
2. **No partial implementations.** Either a feature works end-to-end or it's not added.
3. **No backwards-compat shims.** If something is wrong, fix it directly.
4. **Test the rendering path.** Before writing full draw code, test with a minimal shape (red rect + green circle) to confirm the node type renders at all.

---

## Simulation constants (B dictionary in Sim.gd)
Key balancing levers: `mast_threshold` (0.75), `ibd_warn` (0.5), `ibd_severe` (0.7), `disease_spread` (0.08), `predator_kill_base` (0.04). Adjust these before touching agent logic.

---

## Known issues / next improvements
- IBD starts high (~72%) because initial genome pool is small (12 kakapos, limited alleles). Consider expanding `ALLELES` pool in `make_genome()`.
- Speed mode 4 (⚡ skip-to-event) is wired but not implemented — currently same as pause.
- Click-to-select only hits the exact tile; kakapos on adjacent tiles are missed if crowded.
- Report panel (left side) only appears after `report_ready` signal fires (every 30 days).
