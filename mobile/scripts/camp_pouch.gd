extends Control

# 挂机时左上角的小牌：灵砂数和队伍生命。灵砂进账时牌子跳一下。
# 行善换来的蒙荫在身时，右边多一顶小伞盖。读屏和长按提示用 accessibility_name / tooltip_text 讲全话。

const INK := Color("#f1dfb4")
const COIN := Color("#e0b76c")
const LIFE := Color("#bc3624")
const SHADE := Color("#4f6b2e")
const ICON := 30.0

var silver := 0
var health := 1.0
var relief := false
var _bump := 0.0
var _plate := ArtPlate.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(124.0, 54.0)
	_plate.texture = preload("res://art/ui-icons/paper-card.png")
	_plate.corner_limit = 20
	_plate.modulate_color = Color(1, 1, 1, 0.91)

func show_state(coins: int, current: int, total: int, shaded: bool) -> void:
	if coins > silver and silver > 0:
		_bump = 1.0
	silver = coins
	health = clampf(float(current) / maxf(total, 1), 0.0, 1.0)
	relief = shaded
	tooltip_text = "灵砂 %d · 队伍生命 %d/%d%s" % [silver, current, total, " · 蒙荫" if relief else ""]
	accessibility_name = tooltip_text
	queue_redraw()

func _process(delta: float) -> void:
	if _bump > 0.0:
		_bump = maxf(0.0, _bump - delta * 3.2)
		queue_redraw()

func _draw() -> void:
	draw_style_box(_plate, Rect2(Vector2.ZERO, size))
	var lift := sin(_bump * PI) * 4.0
	var center := Vector2(10.0 + ICON * 0.5, 6.0 + ICON * 0.5 + 2.0 - lift)
	# 占位的铜钱：圆里一个方孔
	draw_circle(center, ICON * 0.5, Color(COIN, 0.9), true, -1.0, true)
	draw_rect(Rect2(center - Vector2.ONE * ICON * 0.14, Vector2.ONE * ICON * 0.28), Color("#3a2a1a"))
	var font := get_theme_default_font()
	var baseline := Vector2(10.0 + ICON + 8.0, center.y + 7.0 + lift)
	draw_string_outline(font, baseline, str(silver), HORIZONTAL_ALIGNMENT_LEFT, -1, 19, 4, Color("#182a2c"))
	draw_string(font, baseline, str(silver), HORIZONTAL_ALIGNMENT_LEFT, -1, 19, INK.lerp(COIN, 0.35 + 0.4 * _bump))
	if relief:
		var shade := Vector2(size.x - 16.0, 17.0)
		draw_arc(shade, 8.0, PI, TAU, 16, SHADE, 2.0, true)
		draw_line(shade, shade + Vector2(0.0, 11.0), SHADE, 1.6, true)
		draw_arc(shade + Vector2(-2.5, 11.0), 2.5, 0.0, PI, 8, SHADE, 1.6, true)
	var bar := Rect2(10.0, size.y - 8.0, size.x - 20.0, 3.0)
	draw_rect(bar.grow(1.0), Color("#b39254"))
	draw_rect(bar, Color("#2a2622"))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * health, bar.size.y)), LIFE)
