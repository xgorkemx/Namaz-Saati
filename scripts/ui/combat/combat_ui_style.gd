class_name CombatUIStyle
extends RefCounted
## Shared look for the combat UI (crosshair, ammo panel, weapon wheel).
## Matches scripts/ui/hud.gd: dark translucent panels with 10 px corners,
## white text with a soft black shadow, amber / green accents.
##
## The project runs with stretch mode "disabled", so every size here is a
## design value at 1080p and is multiplied by `ui_scale()` at draw time.

const PANEL_BG := Color(0.04, 0.05, 0.07, 0.62)
const PANEL_BG_STRONG := Color(0.035, 0.04, 0.055, 0.86)
const PANEL_BORDER := Color(1, 1, 1, 0.08)
const TEXT := Color(1, 1, 1)
const TEXT_DIM := Color(0.8, 0.82, 0.85)
const TEXT_FAINT := Color(1, 1, 1, 0.45)
const SHADOW := Color(0, 0, 0, 0.75)
const ACCENT := Color(1, 0.8, 0.35)
const ACCENT_HOT := Color(1, 0.55, 0.15)
const GOOD := Color(0.35, 0.85, 0.45)
const DANGER := Color(1, 0.27, 0.22)
const DISABLED := Color(0.55, 0.57, 0.6, 0.55)
const BAR_BG := Color(1, 1, 1, 0.12)

## Design resolution height; ui_scale() = viewport height / this.
const REFERENCE_HEIGHT := 1080.0

static var _bold: FontVariation


## Scale factor for a control's viewport (1.0 at 1080p, 0.67 at 720p, 2.0 at 4K).
static func ui_scale(c: CanvasItem) -> float:
	if c == null or not c.is_inside_tree():
		return 1.0
	var h := c.get_viewport_rect().size.y
	return clampf(h / REFERENCE_HEIGHT, 0.5, 4.0)


## Font size for a 1080p design size, never below a readable minimum.
static func font_px(base: float, s: float, minimum := 11) -> int:
	return maxi(roundi(base * s), minimum)


## Anchors `c` to all four edges of its parent with zero offsets. Works
## before the control is in the tree (unlike the anchor presets, which
## derive offsets from the current parent rect).
static func fill_parent(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


static func font() -> Font:
	return ThemeDB.fallback_font


## Default font with synthetic emboldening (headers, big numbers).
static func bold() -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = ThemeDB.fallback_font
		_bold.variation_embolden = 0.55
	return _bold


static func panel_style(s: float, bg := PANEL_BG, radius := 10.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(roundi(radius * s))
	sb.border_color = PANEL_BORDER
	sb.set_border_width_all(maxi(1, roundi(s)))
	sb.anti_aliasing = true
	return sb


## Draws text with the HUD's drop shadow. `pos` is the baseline-left point.
static func text(ci: CanvasItem, f: Font, pos: Vector2, t: String, size: int, color: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, shadow_px := 2.0) -> void:
	if shadow_px > 0.0:
		var sc := SHADOW
		sc.a *= color.a
		ci.draw_string(f, pos + Vector2(shadow_px, shadow_px), t, align, width, size, sc)
	ci.draw_string(f, pos, t, align, width, size, color)


## Largest font size <= `size` at which `t` fits in `max_width`.
static func fit_size(f: Font, t: String, size: int, max_width: float, minimum := 10) -> int:
	var sz := size
	while sz > minimum and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > max_width:
		sz -= 1
	return sz


## Horizontal bar with rounded ends.
static func bar(ci: CanvasItem, r: Rect2, fraction: float, fill: Color, bg := BAR_BG) -> void:
	var rad := r.size.y * 0.5
	_round_rect(ci, r, rad, bg)
	if fraction > 0.001:
		var fr := Rect2(r.position, Vector2(maxf(r.size.x * clampf(fraction, 0.0, 1.0), r.size.y), r.size.y))
		_round_rect(ci, fr, rad, fill)


static func _round_rect(ci: CanvasItem, r: Rect2, rad: float, c: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(roundi(rad))
	sb.anti_aliasing = true
	sb.draw(ci.get_canvas_item(), r)


## Draws `tex` fitted inside `r` (keeping aspect), centred.
static func draw_fit(ci: CanvasItem, tex: Texture2D, r: Rect2, modulate := Color.WHITE) -> void:
	if tex == null:
		return
	var ts := tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var k := minf(r.size.x / ts.x, r.size.y / ts.y)
	var sz := ts * k
	ci.draw_texture_rect(tex, Rect2(r.position + (r.size - sz) * 0.5, sz), false, modulate)
