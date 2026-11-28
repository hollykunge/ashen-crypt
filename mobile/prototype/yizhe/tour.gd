extends Node2D
## 巡演路线图：戏班从最下面出发，一站一站往上走，到岳王庙收尾。
## 每站在相连的两三个村子里挑一个：不同的村子闹不同的妖，谢戏给不同的碎片。
##
##   godot --path mobile res://prototype/yizhe/tour.tscn                       # 开窗口玩
##   godot --path mobile res://prototype/yizhe/tour.tscn -- fresh              # 清掉存档从头走
##   godot --path mobile --fixed-fps 30 res://prototype/yizhe/tour.tscn -- fresh auto cap=<目录> every=30
##                                                                             # 机器人走完一趟并录帧
##   ... -- skip=3                     # 把钟往后拨 3 小时，看挂机攒的供品（手动时按 T 也是拨一小时）
##   ... -- auto idle=2                # 机器人每演完一村就当作离开了 2 小时

const TourState = preload("res://prototype/yizhe/tour_state.gd")
const FONT = preload("res://art/fonts/body.ttf")
const HEAD = preload("res://art/fonts/heading.ttf")
const BACKDROP = preload("res://art/piying/stage/river-portrait.webp")
const CELL := Vector2(160, 96)
const PIVOT := Vector2(80, 76)

static var _fresh_done := false
static var _skip_done := false

var W := 390.0
var H := 844.0
var t := 0.0
var selected := ""
var album := false
var toast := {}
var toast_t := -9.0
var _icons := {}
var _monster_tex := {}
var _start_btn := Rect2()
var _album_btn := Rect2()
var _again_btn := Rect2()
var _close_btn := Rect2()
var _offer_btn := Rect2()
## 收供时飞向图谱的碎片：{f, from, t0}
var flies: Array = []

var auto := false
var _cap_dir := ""
var _cap_every := 30
var _auto_step := 0
var _auto_t := 0.0
var _idle_hours := 0.0


func _ready() -> void:
	randomize()
	for a in OS.get_cmdline_user_args():
		if a == "auto":
			auto = true
		elif a == "fresh" and not _fresh_done:
			TourState.reset_all()
		elif a.begins_with("cap="):
			_cap_dir = a.substr(4)
		elif a.begins_with("every="):
			_cap_every = int(a.substr(6))
		elif a.begins_with("skip=") and not _skip_done:
			TourState.skew += float(a.substr(5)) * 3600.0
		elif a.begins_with("idle="):
			_idle_hours = float(a.substr(5))
	_fresh_done = true
	_skip_done = true
	if auto and _idle_hours > 0.0 and not TourState.last_result.is_empty():
		TourState.skew += _idle_hours * 3600.0
	if _cap_dir != "":
		Engine.max_fps = 0
	TourState.load_data()
	for id in TourState.VILLAGES:
		var v: Dictionary = TourState.VILLAGES[id]
		if v.has("ground"):
			_icons[id] = load("res://art/piying/stage/%s.png" % v.ground)
	for m in TourState.MONSTERS:
		var tex := CanvasTexture.new()
		tex.diffuse_texture = load("res://art/piying/monsters/%s.png" % TourState.MONSTERS[m].art)
		tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_monster_tex[m] = tex
	var away := TourState.away_seconds()
	if not TourState.last_result.is_empty() and away < 600.0:
		toast = TourState.last_result.duplicate()
		toast.kind = "result"
		toast_t = 0.0
	elif away >= 600.0 and TourState.offers_total() > 0:
		# 离开了一阵子回来：先告诉玩家徒弟们攒了多少
		var n := 0
		for id in TourState.load_data().patrons:
			if TourState.offer_ready(id) > 0:
				n += 1
		toast = {"kind": "away", "away": away, "villages": n, "pieces": TourState.offers_total()}
		toast_t = 0.0
	TourState.last_result = {}
	TourState.save()


func _process(delta: float) -> void:
	t += delta
	var size := get_viewport_rect().size
	W = size.x
	H = size.y
	if auto:
		_bot(delta)
	queue_redraw()
	if _cap_dir != "":
		TourState.capture(get_viewport(), _cap_dir, _cap_every)


# ---------------------------------------------------------------- 地图坐标

func _map_rect() -> Rect2:
	return Rect2(20.0, 160.0, W - 40.0, H - 160.0 - 300.0)


func _pos(id: String) -> Vector2:
	var v: Dictionary = TourState.VILLAGES[id]
	var r := _map_rect()
	var y := r.end.y - float(v.layer) / 3.0 * r.size.y
	return Vector2(r.position.x + float(v.x) * r.size.x, y)


func _state_of(id: String) -> String:
	var d := TourState.load_data()
	if id == d.at:
		return "here"
	if id in d.cleared or id == "start":
		return "cleared"
	if id in TourState.reachable():
		return "open"
	return "locked"


# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if auto:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
			TourState.reset_all()
			selected = ""
		elif event.keycode == KEY_ENTER and selected != "":
			_go(selected)
		elif event.keycode == KEY_T:
			TourState.skew += 3600.0
		return
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# 手机上一次触摸还会模拟出一次鼠标点击，别算两下（不然图谱刚打开就被关上）
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		pos = event.position
	else:
		return
	_click(pos)


func _click(pos: Vector2) -> void:
	if album:
		album = false
		return
	if TourState.tour_done() and _again_btn.has_point(pos):
		TourState.new_tour()
		selected = ""
		return
	if _album_btn.has_point(pos):
		album = true
		return
	if _offer_btn.has_point(pos) and TourState.offers_total() > 0:
		_collect(TourState.load_data().patrons.keys())
		return
	if selected != "" and _start_btn.has_point(pos):
		_go(selected)
		return
	for id in TourState.VILLAGES:
		if id == "start":
			continue
		if _pos(id).distance_to(pos) < 38.0:
			selected = id
			if TourState.offer_ready(id) > 0:
				_collect([id])
			return


func _go(id: String) -> void:
	if not id in TourState.reachable():
		return
	TourState.village = id
	var duel: bool = TourState.VILLAGES[id].get("duel", false)
	get_tree().change_scene_to_file("res://prototype/yizhe/%s.tscn" % ("duel" if duel else "yizhe"))


## 收供：碎片从各村飞进右上角的图谱，顶上弹一条得了什么
func _collect(ids: Array) -> void:
	var from := {}
	for id in ids:
		from[id] = TourState.offer_ready(id)
	var res := TourState.collect(ids)
	if res.drops.is_empty():
		return
	var k := 0
	for id in from:
		var pool := TourState.offer_pool(id)
		for j in from[id]:
			flies.append({"f": pool[j % pool.size()], "from": _pos(id), "t0": t + 0.07 * k})
			k += 1
	# 飞的颜色按真正得到的碎片来排
	var got: Array = []
	for f in res.drops:
		for j in res.drops[f]:
			got.append(f)
	for j in mini(flies.size(), got.size()):
		flies[flies.size() - got.size() + j].f = got[j]
	toast = {"kind": "offer", "drops": res.drops, "goals": res.goals}
	toast_t = t


func _bot(delta: float) -> void:
	_auto_t += delta
	if _auto_t < 1.6:
		return
	_auto_t = 0.0
	if TourState.offers_total() > 0 and not album:
		_collect(TourState.load_data().patrons.keys())
		_auto_t = -1.4
		return
	if TourState.tour_done():
		# 走完一趟：翻开图谱看一眼就收工
		if not album:
			album = true
		elif _cap_dir != "":
			get_tree().quit()
		else:
			album = false
			TourState.new_tour()
		return
	if selected == "" or not selected in TourState.reachable():
		var open: Array = TourState.reachable()
		selected = open[randi() % open.size()]
	else:
		_go(selected)


# ---------------------------------------------------------------- 画

func _draw() -> void:
	_draw_backdrop()
	_draw_header()
	_draw_paths()
	for id in TourState.VILLAGES:
		_draw_node(id)
	_draw_panel()
	_draw_flies()
	_draw_toast()
	if TourState.tour_done():
		_draw_done()
	if album:
		_draw_album()


func _draw_backdrop() -> void:
	# 夜色江景铺满，压暗；底下一层暖光，像戏班的灯照着地图
	var tex_size := BACKDROP.get_size()
	var k := maxf(W / tex_size.x, H / tex_size.y)
	var size := tex_size * k
	draw_texture_rect(BACKDROP, Rect2((Vector2(W, H) - size) * 0.5, size), false, Color(0.62, 0.66, 0.66))
	draw_rect(Rect2(0, 0, W, 110), Color(0.04, 0.06, 0.07, 0.75))
	draw_rect(Rect2(0, H - 250, W, 250), Color(0.06, 0.035, 0.025, 0.92))
	draw_line(Vector2(0, H - 250), Vector2(W, H - 250), Color(0.7, 0.5, 0.25, 0.6), 1.5)


func _draw_header() -> void:
	var d := TourState.load_data()
	_text(HEAD, "巡演路线", Vector2(W * 0.5, 44.0), 26, Color(0.96, 0.86, 0.62), true)
	_text(FONT, "第 %d 趟 · 已演 %d 村" % [int(d.tour), d.cleared.size()], Vector2(W * 0.5, 72.0), 14,
		Color(0.8, 0.82, 0.78), true)
	# 右上角：图谱
	_album_btn = Rect2(W - 82.0, 22.0, 64.0, 58.0)
	TourState.draw_frag(self, "scale", _album_btn.get_center() + Vector2(0, -8), 15.0)
	_text(FONT, "图谱", _album_btn.get_center() + Vector2(0, 26), 13, Color(0.9, 0.85, 0.7), true)
	var ready := 0
	for g in TourState.GOALS:
		if not TourState.has_goal(g.id) and _goal_ready(g) >= 1.0:
			ready += 1
	_draw_offer_btn()


## 左上角：供桌。有供品就亮，点一下全收；空着就写下一片还要多久
func _draw_offer_btn() -> void:
	var d := TourState.load_data()
	_offer_btn = Rect2()
	if d.patrons.is_empty():
		return
	_offer_btn = Rect2(14.0, 22.0, 70.0, 58.0)
	var c := _offer_btn.get_center() + Vector2(0, -8)
	var n := TourState.offers_total()
	if n > 0:
		var glow := 0.5 + 0.5 * sin(t * 4.0)
		draw_circle(c, 22.0 + glow * 3.0, Color(1.0, 0.75, 0.35, 0.16 + glow * 0.12))
	_draw_plate(c, 17.0, n > 0)
	if n > 0:
		_text(HEAD, "收供 %d" % n, c + Vector2(0, 34), 14, Color(1.0, 0.86, 0.5), true)
	else:
		var wait := INF
		for id in d.patrons:
			wait = minf(wait, (1.0 - TourState.offer_progress(id)) * TourState.offer_every(id))
		_text(FONT, "%s后上供" % _dur(wait), c + Vector2(0, 34), 12, Color(0.78, 0.74, 0.66), true)


## 一只供盘：木色圆盘，有供品时上面摞着金色碎片
func _draw_plate(c: Vector2, r: float, full: bool) -> void:
	draw_circle(c + Vector2(0, 3), r, Color(0.2, 0.08, 0.03))
	draw_circle(c, r, Color(0.55, 0.28, 0.1))
	draw_circle(c, r * 0.72, Color(0.42, 0.2, 0.07))
	draw_arc(c, r, 0, TAU, 32, Color(0.95, 0.72, 0.35), 1.5)
	if full:
		TourState.draw_frag(self, "lotus", c + Vector2(-r * 0.25, r * 0.05), r * 0.45)
		TourState.draw_frag(self, "scale", c + Vector2(r * 0.3, -r * 0.15), r * 0.4)


func _dur(sec: float) -> String:
	var m := int(ceil(sec / 60.0))
	if m < 60:
		return "%d分" % maxi(m, 1)
	if m % 60 == 0:
		return "%d小时" % (m / 60)
	return "%d小时%d分" % [m / 60, m % 60]


func _goal_ready(g: Dictionary) -> float:
	var have := 0.0
	var need := 0.0
	for f in g.need:
		have += minf(TourState.frag_count(f), g.need[f])
		need += g.need[f]
	return have / maxf(need, 1.0)


func _draw_paths() -> void:
	var d := TourState.load_data()
	var walked: Array = ["start"] + d.cleared
	for id in TourState.VILLAGES:
		for n in TourState.VILLAGES[id].next:
			var a := _pos(id)
			var b := _pos(n)
			var on: bool = id in walked and n in walked and TourState.VILLAGES[n].layer == TourState.VILLAGES[id].layer + 1
			var open: bool = id == d.at and n in TourState.reachable()
			var col := Color(0.95, 0.75, 0.35, 0.95) if on else (Color(1.0, 0.85, 0.55, 0.55 + 0.3 * sin(t * 4.0)) if open else Color(0.75, 0.8, 0.78, 0.28))
			var steps := int(a.distance_to(b) / 11.0)
			for k in range(2, steps - 1):
				var p := a.lerp(b, float(k) / steps)
				draw_circle(p, 2.6 if on or open else 2.0, col)


func _draw_node(id: String) -> void:
	var v: Dictionary = TourState.VILLAGES[id]
	var p := _pos(id)
	var st := _state_of(id)
	var r := 30.0
	if id == "start":
		draw_circle(p, 22.0, Color(0.25, 0.08, 0.04, 0.9))
		draw_arc(p, 22.0, 0, TAU, 32, Color(0.9, 0.65, 0.3), 2.0)
		_text(HEAD, "班", p + Vector2(0, 7), 18, Color(0.98, 0.85, 0.55), true)
		_text(FONT, "戏班出发", p + Vector2(0, 42), 13, Color(0.9, 0.85, 0.75), true)
		if st == "here":
			_draw_flag(p + Vector2(18, -26))
		return
	if st == "open":
		var glow := 0.5 + 0.5 * sin(t * 4.0)
		draw_circle(p, r + 8.0 + glow * 4.0, Color(1.0, 0.75, 0.35, 0.18 + glow * 0.12))
	if id == selected:
		draw_arc(p, r + 6.0, 0, TAU, 40, Color(1.0, 0.9, 0.6), 2.5)
	# 一枚圆的牛皮章，里面贴村子的景片
	var paper := Color(0.95, 0.8, 0.52) if st != "locked" else Color(0.45, 0.42, 0.38)
	draw_circle(p, r, paper)
	if _icons.has(id):
		var tex: Texture2D = _icons[id]
		var s := tex.get_size()
		var k := (r * 1.55) / maxf(s.x, s.y)
		var tint := Color(1, 1, 1) if st != "locked" else Color(0.5, 0.5, 0.5, 0.8)
		draw_texture_rect(tex, Rect2(p - s * k * 0.5 + Vector2(0, 2), s * k), false, tint)
	draw_arc(p, r, 0, TAU, 40, Color(0.35, 0.12, 0.05), 2.5)
	var name_col := Color(0.98, 0.9, 0.72) if st != "locked" else Color(0.62, 0.64, 0.62)
	_text(HEAD, v.name, p + Vector2(0, r + 20.0), 15, name_col, true)
	if v.get("boss", false):
		_text(FONT, "大戏", p + Vector2(0, -r - 8.0), 12, Color(1.0, 0.55, 0.35), true)
	if st == "cleared" or st == "here":
		# 演过了：盖一个朱红的「演」字章
		var seal := p + Vector2(r * 0.7, r * 0.55)
		draw_rect(Rect2(seal - Vector2(11, 11), Vector2(22, 22)), Color(0.78, 0.16, 0.1, 0.92))
		_text(HEAD, "演", seal + Vector2(0, 6), 14, Color(1.0, 0.92, 0.85), true)
	if st == "here":
		_draw_flag(p + Vector2(-r * 0.6, -r - 4.0))
	if TourState.is_patron(id):
		_draw_offer_badge(id, p + Vector2(r * 0.78, -r * 0.62))


## 驻场村子右上角的小供盘：外圈是下一片的进度，里面是摆了几片；摆满了就一闪一闪
func _draw_offer_badge(id: String, at: Vector2) -> void:
	var n := TourState.offer_ready(id)
	var full := n >= TourState.OFFER_CAP
	if full:
		draw_circle(at, 15.0 + 2.0 * sin(t * 6.0), Color(1.0, 0.6, 0.25, 0.35))
	draw_circle(at, 11.0, Color(0.16, 0.06, 0.02, 0.95))
	draw_arc(at, 11.0, -PI * 0.5, -PI * 0.5 + TAU * TourState.offer_progress(id), 24, Color(1.0, 0.8, 0.4), 2.5)
	if n > 0:
		TourState.draw_frag(self, TourState.VILLAGES[id].bonus, at, 6.5)
		_text(HEAD, "%d" % n, at + Vector2(12.0, 14.0), 12, Color(1.0, 0.9, 0.6), true)
	else:
		_text(FONT, "供", at + Vector2(0, 4.5), 11, Color(0.85, 0.7, 0.45), true)


func _draw_flag(at: Vector2) -> void:
	# 戏班的小旗：竿子加一面三角旗，随风摆
	draw_line(at, at + Vector2(0, 30), Color(0.35, 0.2, 0.08), 2.5)
	var wave := sin(t * 5.0) * 3.0
	draw_colored_polygon(PackedVector2Array([at, at + Vector2(24, 6 + wave), at + Vector2(0, 13)]), Color(0.85, 0.18, 0.1))
	_text(HEAD, "戏", at + Vector2(8, 11), 9, Color(1, 0.9, 0.7), true)


func _draw_panel() -> void:
	var top := H - 238.0
	_start_btn = Rect2()
	if selected == "":
		var msg := "点一个亮着的村子，看看那里闹什么妖"
		if TourState.tour_done():
			msg = "这一趟演完了"
		_text(FONT, msg, Vector2(W * 0.5, top + 40.0), 15, Color(0.88, 0.8, 0.66), true)
		_draw_bag(top + 90.0)
		return
	var v: Dictionary = TourState.VILLAGES[selected]
	var st := _state_of(selected)
	_text(HEAD, v.title, Vector2(22.0, top + 26.0), 19, Color(0.98, 0.86, 0.6), false)
	if TourState.is_patron(selected):
		var line := "徒弟驻场 · %s一片 · 供桌 %d/%d" % [_dur(TourState.offer_every(selected)),
			TourState.offer_ready(selected), TourState.OFFER_CAP]
		var lw := FONT.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		_text(FONT, line, Vector2(W - 20.0 - lw, top + 4.0), 11, Color(0.95, 0.75, 0.42), false)
	draw_multiline_string(FONT, Vector2(22.0, top + 52.0), v.story, HORIZONTAL_ALIGNMENT_LEFT, W - 44.0, 13, 3,
		Color(0.86, 0.8, 0.7))
	# 闹的妖
	var y := top + 120.0
	_text(FONT, "妖", Vector2(22.0, y + 4.0), 13, Color(0.75, 0.68, 0.58), false)
	var x := 62.0
	for m in v.foes:
		var tex: CanvasTexture = _monster_tex[m]
		var region := Rect2(Vector2(3, 1) * CELL * 3.0, CELL * 3.0)
		var px := 46.0 / 64.0
		draw_set_transform(Vector2(x + 10.0, y + 22.0), 0.0, Vector2(-px, px))
		draw_texture_rect_region(tex, Rect2(-PIVOT, CELL), region)
		draw_set_transform(Vector2.ZERO)
		_text(FONT, TourState.MONSTERS[m].name, Vector2(x + 6.0, y + 38.0), 11, Color(0.9, 0.82, 0.7), true)
		x += 62.0
	# 谢戏给什么碎片
	_text(FONT, "谢戏", Vector2(W * 0.5 + 30.0, y + 4.0), 13, Color(0.75, 0.68, 0.58), false)
	var frags: Array = []
	for m in v.foes:
		var f: String = TourState.MONSTERS[m].frag
		if not f in frags:
			frags.append(f)
	if not v.bonus in frags:
		frags.append(v.bonus)
	for k in frags.size():
		var fx := W * 0.5 + 80.0 + k * 40.0
		TourState.draw_frag(self, frags[k], Vector2(fx, y), 13.0)
		_text(FONT, TourState.FRAGS[frags[k]].name, Vector2(fx, y + 28.0), 10, Color(0.85, 0.8, 0.7), true)
	# 开演
	if st == "open":
		_start_btn = Rect2(W * 0.5 - 80.0, H - 64.0, 160.0, 44.0)
		draw_rect(_start_btn, Color(0.7, 0.14, 0.08))
		draw_rect(_start_btn, Color(0.98, 0.75, 0.35), false, 2.0)
		_text(HEAD, "开 演", _start_btn.get_center() + Vector2(0, 8), 20, Color(1.0, 0.93, 0.8), true)
	else:
		var why := "已经演过了" if st in ["cleared", "here"] else "还走不到这里"
		_text(FONT, why, Vector2(W * 0.5, H - 38.0), 14, Color(0.7, 0.64, 0.56), true)


## 没选村子时：底下列一排碎片存量
func _draw_bag(y: float) -> void:
	var keys := TourState.FRAGS.keys()
	var span := (W - 40.0) / keys.size()
	for k in keys.size():
		var x := 20.0 + span * (k + 0.5)
		var n := TourState.frag_count(keys[k])
		TourState.draw_frag(self, keys[k], Vector2(x, y), 16.0, 1.0 if n > 0 else 0.35)
		_text(FONT, TourState.FRAGS[keys[k]].name, Vector2(x, y + 34.0), 11, Color(0.85, 0.8, 0.7), true)
		_text(HEAD, "%d" % n, Vector2(x, y + 54.0), 14, Color(1.0, 0.85, 0.5), true)


func _draw_toast() -> void:
	if toast.is_empty():
		return
	var age := t - toast_t
	if age > 4.0:
		return
	var a := clampf(age / 0.3, 0.0, 1.0) * clampf((4.0 - age) / 0.5, 0.0, 1.0)
	var goals: Array = toast.get("goals", [])
	var box := Rect2(30.0, 118.0, W - 60.0, 70.0 + (22.0 if not goals.is_empty() else 0.0))
	draw_rect(box, Color(0.08, 0.04, 0.02, 0.88 * a))
	draw_rect(box, Color(0.9, 0.65, 0.3, a), false, 1.5)
	if not goals.is_empty():
		var names: Array = []
		for g in goals:
			names.append(TourState.goal(g).name)
		_text(HEAD, "图谱收齐：" + "、".join(names), Vector2(W * 0.5, box.position.y + 76.0), 14, Color(1.0, 0.55, 0.35, a), true)
	if toast.kind == "away":
		_text(HEAD, "离开了 %s" % _dur(toast.away), Vector2(W * 0.5, box.position.y + 26.0), 16, Color(1.0, 0.85, 0.55, a), true)
		_text(FONT, "徒弟在 %d 个村子唱了戏，供桌上摆了 %d 片" % [toast.villages, toast.pieces],
			Vector2(W * 0.5, box.position.y + 50.0), 13, Color(0.92, 0.86, 0.75, a), true)
		return
	if toast.kind == "offer":
		_text(HEAD, "乡亲上供", Vector2(W * 0.5, box.position.y + 24.0), 16, Color(1.0, 0.85, 0.55, a), true)
		_text(FONT, "得 " + _drops_text(toast.drops), Vector2(W * 0.5, box.position.y + 50.0), 13, Color(0.92, 0.86, 0.75, a), true)
		return
	var v: Dictionary = TourState.VILLAGES[toast.village]
	if not toast.win:
		_text(HEAD, "%s · 灯灭了，改日再来" % v.name, box.get_center() + Vector2(0, 7), 16, Color(0.9, 0.75, 0.6, a), true)
		return
	_text(HEAD, "%s 演毕 · %s" % [v.name, toast.grade], Vector2(W * 0.5, box.position.y + 24.0), 16, Color(1.0, 0.85, 0.55, a), true)
	_text(FONT, "得 " + _drops_text(toast.drops), Vector2(W * 0.5, box.position.y + 50.0), 13, Color(0.92, 0.86, 0.75, a), true)


func _drops_text(drops: Dictionary) -> String:
	var parts: Array = []
	for f in drops:
		parts.append("%s×%d" % [TourState.FRAGS[f].name, drops[f]])
	return "  ".join(parts)


## 收供的碎片沿一道弧飞进图谱
func _draw_flies() -> void:
	var to := _album_btn.get_center() + Vector2(0, -8)
	var keep: Array = []
	for fl in flies:
		var k: float = (t - fl.t0) / 0.8
		if k > 1.0:
			continue
		keep.append(fl)
		if k < 0.0:
			TourState.draw_frag(self, fl.f, fl.from, 8.0)
			continue
		var e := k * k * (3.0 - 2.0 * k)
		var p: Vector2 = fl.from.lerp(to, e) + Vector2(0, -90.0 * sin(PI * e))
		TourState.draw_frag(self, fl.f, p, 9.0 - 3.0 * e)
	flies = keep


func _draw_done() -> void:
	var box := Rect2(40.0, H * 0.36, W - 80.0, 120.0)
	draw_rect(box, Color(0.08, 0.04, 0.02, 0.9))
	draw_rect(box, Color(0.95, 0.7, 0.3), false, 2.0)
	_text(HEAD, "巡演圆满", box.get_center() + Vector2(0, -22), 26, Color(1.0, 0.85, 0.5), true)
	_again_btn = Rect2(box.get_center().x - 70.0, box.end.y - 50.0, 140.0, 36.0)
	draw_rect(_again_btn, Color(0.7, 0.14, 0.08))
	_text(HEAD, "再走一趟", _again_btn.get_center() + Vector2(0, 7), 16, Color(1.0, 0.92, 0.8), true)
	_text(FONT, "妖更凶，碎片留着", Vector2(box.get_center().x, box.end.y + 22.0), 12, Color(0.85, 0.78, 0.65), true)


func _draw_album() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.02, 0.01, 0.93))
	_text(HEAD, "图谱", Vector2(W * 0.5, 70.0), 28, Color(1.0, 0.85, 0.55), true)
	_text(FONT, "碎片攒够了自动收进来，点任意处关上", Vector2(W * 0.5, 98.0), 13, Color(0.8, 0.72, 0.6), true)
	var y := 140.0
	for g in TourState.GOALS:
		var done := TourState.has_goal(g.id)
		var row := Rect2(20.0, y, W - 40.0, 92.0)
		draw_rect(row, Color(0.16, 0.07, 0.035) if not done else Color(0.3, 0.12, 0.05))
		draw_rect(row, Color(0.75, 0.5, 0.22, 0.8 if done else 0.35), false, 1.5)
		var f: String = g.need.keys()[0]
		TourState.draw_frag(self, f, Vector2(row.position.x + 38.0, row.get_center().y), 22.0, 1.0 if done else 0.75)
		_text(HEAD, g.name, Vector2(row.position.x + 76.0, y + 28.0), 18, Color(1.0, 0.86, 0.55) if done else Color(0.92, 0.84, 0.7), false)
		_text(FONT, g.reward, Vector2(row.position.x + 76.0, y + 52.0), 13, Color(0.85, 0.78, 0.66), false)
		if done:
			_text(HEAD, "已收", Vector2(row.end.x - 34.0, y + 34.0), 16, Color(0.9, 0.25, 0.15), true)
		else:
			var need: int = g.need[f]
			var have := mini(TourState.frag_count(f), need)
			var bar := Rect2(row.position.x + 76.0, y + 66.0, row.size.x - 150.0, 7.0)
			draw_rect(bar, Color(0.08, 0.04, 0.02))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * have / need, bar.size.y)), TourState.FRAGS[f].color)
			_text(FONT, "%s %d/%d" % [TourState.FRAGS[f].name, have, need], Vector2(row.end.x - 36.0, y + 74.0), 12,
				Color(0.9, 0.82, 0.7), true)
		y += 102.0


func _text(font: Font, s: String, pos: Vector2, size: int, col: Color, centered: bool) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(font, pos - Vector2(w * 0.5 if centered else 0.0, 0.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
