extends Node2D
## 一折试玩「石桥驱妖」：戏班开锣，幕上的妖影活了，班主踩着锣鼓点跟它对打。
##
## 玩法只有三样：
##   点屏幕 —— 金点「打」到线上时点：出招，点准了锣才响（你打的就是那声「仓」）
##             红点「挡」到线上时点：格挡
##   上划   —— 离灯：影人往灯那边退，影子变大变糊，一刀顶三刀，但挡不住
##   下划   —— 贴幕：影子缩回来，又能挡了
## 点准了台下叫好，叫好攒满就是「满堂彩」：添一盏灯、两小节伤害翻倍。挨打灭灯，五盏全灭这折就演砸了。
##
##   godot --path mobile res://prototype/yizhe/yizhe.tscn                      # 开窗口玩（空格出招，W/S 离灯贴幕）
##   godot --path mobile res://prototype/yizhe/yizhe.tscn -- auto              # 机器人自己打一遍
##   godot --path mobile --fixed-fps 30 res://prototype/yizhe/yizhe.tscn -- auto cap=<目录> every=15
##                                                                             # 录帧（每 15 帧存一张）

const Luogu = preload("res://prototype/yizhe/luogu.gd")
const TourState = preload("res://prototype/yizhe/tour_state.gd")
const PuppetHero = preload("res://scripts/puppet_hero.gd")
const SHADOW = preload("res://prototype/yizhe/shadow.gdshader")
const FONT = preload("res://art/fonts/body.ttf")
const HEAD = preload("res://art/fonts/heading.ttf")
const HIT_FX = preload("res://art/piying/fx/hit.png")
const CRIT_FX = preload("res://art/piying/fx/crit.png")
const SLASH_FX = preload("res://art/piying/fx/slash.png")

const HERO := "body_f_v2"
const HERO_HEIGHT := 205.0

## 精怪图集（和 monster_art.gd 一样的格子）：0–3 走，4 蓄力，5 出击，6 收势，7 站，8–11 倒下
const CELL := Vector2(160, 96)
const TEXEL := 3.0
const PIVOT := Vector2(80, 76)
const ART_HEIGHT := 64.0

## 判定窗（秒）
const WIN_PERFECT := 0.06
const WIN_OK := 0.13
## 预排多远的锣鼓（秒）：谱面上要提前看得见
const LOOKAHEAD := 2.6
## 谱面上一秒走多少像素
const TRACK_SPEED := 150.0
const LAMPS := 5
const BIG_SCALE := 1.85
const MANTANG_BARS := 2

## 三场：每场一只精怪，一套曲牌和对打的套路。P = 你打的小节，M = 它打的小节；数字是拍子（一小节四拍）
const DEFAULT_ACTS := [
	{"name": "山魈", "art": "shanxiao", "height": 182.0, "hp": 36, "bpm": 96.0, "qupai": "慢长锤",
		"cycle": ["P", "P", "M"], "P": [0.0, 1.0, 2.0], "M": [2.0]},
	{"name": "火狐", "art": "fire-fox", "height": 150.0, "hp": 72, "bpm": 106.0, "qupai": "快长锤",
		"cycle": ["P", "M", "P", "P", "M2"], "P": [0.0, 1.0, 1.5, 2.0], "M": [2.0], "M2": [1.5, 2.5]},
	{"name": "岳卫", "art": "guardian", "height": 172.0, "hp": 140, "bpm": 116.0, "qupai": "急急风",
		"cycle": ["P", "M", "P", "M2"], "P": [0.0, 0.5, 1.0, 2.0], "M": [2.0], "M2": [1.0, 2.0, 2.5],
		"rage_bpm": 132.0},
]
const GLYPH := {"cang": "仓", "cai": "才", "qi": "七", "tai": "台", "da": "大", "dong": "冬", "boom": "仓"}
const INK := Color(0.16, 0.06, 0.03)
const GOLD := Color(0.98, 0.78, 0.36)
const VERMILION := Color(0.86, 0.22, 0.12)


class Layer extends Node2D:
	var painter: Callable
	func _draw() -> void:
		painter.call(self)


var luogu: Luogu
var hero: PuppetHero
var _atlases := {}
var _hit_tex: CanvasTexture
var _crit_tex: CanvasTexture
var _slash_tex: CanvasTexture

var _back: Layer
var _clip: Control
var _scenery: Layer
var _foe_layer: Layer
var _hero_layer: Layer
var _fx_layer: Layer
var _front: Layer
var _hero_mat: ShaderMaterial
var _foe_mat: ShaderMaterial

# 布局（逻辑像素）
var W := 390.0
var H := 844.0
var stage := Rect2()
var floor_y := 0.0
var hero_x := 0.0
var foe_x := 0.0
var density := 1.0

# 状态
var state := "title"  # title / play / win / fail
var now := 0.0
var bars: Array = []  # {t0, beat, kind, act}
var notes: Array = []  # {t, kind: hit/guard, act, done, grade}
var glyphs: Array = []  # {t, ch, strong}
var _next_bar_t := 0.5
var _queue: Array = []
var _cycle_i := 0
var act := 0  # 正在排的那一场
var foes: Array = []  # 每场精怪的状态
var lamps := LAMPS
var max_lamps := LAMPS
var acts: Array = DEFAULT_ACTS
var village := ""  # 从路线图来的村子；空的就是单独试玩
var title := "第一折 · 石桥驱妖"
var short_title := "石桥驱妖"
var ground_tex: Texture2D = preload("res://art/piying/stage/bridge.png")
var hang_tex: Texture2D = preload("res://art/piying/stage/willow.png")
var result := {}  # 演完以后：评价、掉的碎片、新收进图谱的
var cheer := 0.0
var combo := 0
var best_combo := 0
var tally := {"准": 0, "好": 0, "漏": 0, "乱": 0, "挡": 0}
var mantang_until := -1.0
var big := false
var bigness := 0.0
var rage := false
var _tempo_tier := 0

# 主角动作
var _slash_t := -9.0
var _hurt_t := -9.0
var _parry_t := -9.0
var _flash := 0.0
var _shake := 0.0
var _dim_t := -1.0
var _end_t := -1.0

var popups: Array = []  # {text, pos, t0, life, color, size}
var fx: Array = []  # {kind, pos, t0, size}
var hint := ""
var hint_until := -1.0
var banner := ""
var banner_sub := ""
var banner_t := -9.0
var _hints_seen := {}
var _local_seen := {}

# 输入
var _press := {}

# 机器人与录帧
var auto := false
var _cap_dir := ""
var _cap_every := 15
var _frame := 0
var _cap_to := 1e9
var _debug := false


func _ready() -> void:
	randomize()
	for a in OS.get_cmdline_user_args():
		if a == "auto":
			auto = true
		elif a.begins_with("cap="):
			_cap_dir = a.substr(4)
		elif a.begins_with("every="):
			_cap_every = int(a.substr(6))
		elif a == "debug":
			_debug = true
		elif a.begins_with("to="):
			_cap_to = float(a.substr(3))
	luogu = Luogu.new()
	add_child(luogu)
	if _cap_dir != "":
		luogu.audio_clock = false
		luogu.muted = true
		luogu.recording = true
		Engine.max_fps = 0
	density = get_viewport().get_final_transform().get_scale().x
	_layout()
	_build_nodes()
	hero = PuppetHero.new(HERO)
	add_child(hero)
	var style := "凤火"
	if TourState.village != "":
		village = TourState.village
		var v: Dictionary = TourState.VILLAGES[village]
		acts = TourState.acts_for(village)
		title = v.title
		short_title = v.title.split(" · ")[1]
		ground_tex = load("res://art/piying/stage/%s.png" % v.ground)
		hang_tex = load("res://art/piying/stage/%s.png" % v.hang) if v.hang != "" else null
		style = TourState.outfit()
		max_lamps = TourState.max_lamps()
		lamps = max_lamps
	var outfit := {}
	for slot in ["armor", "gloves", "boots"]:
		outfit[slot] = PuppetHero.ROOT + HERO + "/gear/%s/%s" % [slot, style]
	hero.wear(outfit)
	hero.fit(HERO_HEIGHT / PuppetHero.SPRITE_HEIGHT, density)
	hero.present()
	for a in acts:
		var path := "res://art/piying/monsters/%s.png" % a.art
		_atlases[a.art] = _smooth(load(path))
		foes.append({"hp": a.hp, "dead_at": -1.0, "hit_t": -9.0, "parried_t": -9.0, "enter_t": -1.0})
	_hit_tex = _smooth(HIT_FX)
	_crit_tex = _smooth(CRIT_FX)
	_slash_tex = _smooth(SLASH_FX)
	get_viewport().size_changed.connect(_on_resize)
	if auto:
		_begin()


func _smooth(t: Texture2D) -> CanvasTexture:
	var c := CanvasTexture.new()
	c.diffuse_texture = t
	c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return c


func _layout() -> void:
	var size := get_viewport_rect().size
	W = size.x
	H = size.y
	var top := 104.0
	var stage_h := clampf(H * 0.56, 380.0, 520.0)
	stage = Rect2(14.0, top, W - 28.0, stage_h)
	floor_y = stage.end.y - 16.0
	hero_x = stage.position.x + stage.size.x * 0.25
	foe_x = stage.position.x + stage.size.x * 0.77


func _on_resize() -> void:
	_layout()
	_clip.position = stage.position
	_clip.size = stage.size
	for l in [_scenery, _foe_layer, _fx_layer]:
		l.position = -stage.position


func _build_nodes() -> void:
	_back = _layer(self, _draw_back)
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.position = stage.position
	_clip.size = stage.size
	add_child(_clip)
	_scenery = _layer(_clip, _draw_screen)
	_foe_layer = _layer(_clip, _draw_foe)
	_hero_layer = _layer(_clip, _draw_hero)
	_fx_layer = _layer(_clip, _draw_fx)
	for l in [_scenery, _foe_layer, _hero_layer, _fx_layer]:
		l.position = -stage.position
	_hero_mat = ShaderMaterial.new()
	_hero_mat.shader = SHADOW
	_hero_layer.material = _hero_mat
	_foe_mat = ShaderMaterial.new()
	_foe_mat.shader = SHADOW
	_foe_layer.material = _foe_mat
	_front = _layer(self, _draw_front)


func _layer(parent: Node, painter: Callable) -> Layer:
	var l := Layer.new()
	l.painter = painter
	parent.add_child(l)
	return l


# ================================================================ 开锣、排小节

func _begin() -> void:
	state = "play"
	luogu.start()
	_next_bar_t = 0.6
	_queue = ["kai1", "kai2", "siji", "liang", "enter"]
	act = 0
	_banner(title, "开锣", 0.0)


func _tempo() -> float:
	var a: Dictionary = acts[act]
	var bpm: float = a.bpm
	if rage and a.has("rage_bpm"):
		bpm = a.rage_bpm
	return bpm + 4.0 * _tempo_tier


func _schedule() -> void:
	while state == "play" and _next_bar_t < luogu.written_time() + LOOKAHEAD:
		if _queue.is_empty():
			if foes[act].dead_at >= 0.0:
				return
			var cycle: Array = acts[act].cycle
			_queue.append(cycle[_cycle_i % cycle.size()])
			_cycle_i += 1
		var kind: String = _queue.pop_front()
		if kind == "enter" and bars.size() > 0 and bars[-1].kind == "liang" and foes[act].dead_at >= 0.0:
			act += 1
			_cycle_i = 0
			rage = false
		_bar(kind)


func _bar(kind: String) -> void:
	var bpm := 92.0 if kind in ["kai1", "kai2"] else _tempo()
	var beat := 60.0 / bpm
	var t0 := _next_bar_t
	bars.append({"t0": t0, "beat": beat, "kind": kind, "act": act})
	var a: Dictionary = acts[act]
	var rolls := rage and kind in ["P", "M", "M2"]
	match kind:
		"kai1":
			_hits(t0, beat, [[0, "da", 0.8], [0.5, "da", 0.8], [1, "cang", 1.0], [2, "cang", 1.0], [2.5, "cai", 0.8], [3, "cang", 1.0]])
		"kai2":
			_hits(t0, beat, [[0, "cang", 1.0], [0.5, "cai", 0.7], [1, "qi", 0.7], [1.5, "cai", 0.7], [2, "cang", 1.0],
				[2.75, "da", 0.7], [3, "da", 0.8], [3.5, "da", 0.8]])
		"siji":
			_hits(t0, beat, [[0, "da", 0.9], [0.5, "da", 0.9], [1, "cang", 1.0], [2, "cai", 0.9], [2.5, "qi", 0.8], [3, "tai", 0.9]])
		"liang", "final":
			_hits(t0, beat, [[0, "cang", 1.15], [2, "tai", 0.35]])
			if kind == "final" or foes[act].dead_at >= 0.0:
				luogu.at(t0, "cheer", 0.8)
		"enter":
			_hits(t0, beat, [[0, "dong", 0.8], [0.5, "dong", 0.6], [1, "dong", 0.8], [1.5, "dong", 0.6], [2, "dong", 0.8],
				[2.25, "dong", 0.6], [2.5, "dong", 0.8], [2.75, "dong", 0.7], [3, "da", 0.8], [3.5, "da", 0.8]])
		"rage":
			_hits(t0, beat, [[0, "boom", 1.1], [1, "dong", 0.8], [1.5, "dong", 0.8], [2, "dong", 0.9], [2.25, "dong", 0.8],
				[2.5, "dong", 0.9], [2.75, "dong", 0.9], [3, "da", 0.9], [3.5, "da", 0.9]])
		"P":
			var hits: Array = a.P
			for b in hits:
				_note(t0 + b * beat, "hit")
				luogu.at(t0 + b * beat, "da", 0.3)
				glyphs.append({"t": t0 + b * beat, "ch": "仓", "strong": true})
			_hits(t0, beat, [[3, "tai", 0.7]])
		"M", "M2":
			var strikes: Array = a[kind]
			var first: float = strikes[0]
			var cue: Array = []
			for b in [0.0, first - 1.0, first - 0.5]:
				if b >= 0.0 and not b in cue:
					cue.append(b)
			for b in cue:
				_hits(t0, beat, [[b, "da", 0.85]])
			for b in strikes:
				_note(t0 + b * beat, "guard")
				glyphs.append({"t": t0 + b * beat, "ch": "锵", "strong": true})
			if not 3.0 in strikes and not 3.5 in strikes:
				_hits(t0, beat, [[3, "tai", 0.7]])
	if rolls:
		for k in 8:
			luogu.at(t0 + k * 0.5 * beat, "dong", 0.45 if k % 2 == 1 else 0.6)
	_next_bar_t = t0 + 4.0 * beat


func _hits(t0: float, beat: float, list: Array) -> void:
	for h in list:
		var t: float = t0 + float(h[0]) * beat
		luogu.at(t, h[1], h[2])
		glyphs.append({"t": t, "ch": GLYPH.get(h[1], ""), "strong": h[1] in ["cang", "boom"]})


func _note(t: float, kind: String) -> void:
	notes.append({"t": t, "kind": kind, "act": act, "done": false, "grade": "", "bot": t + randf_range(-0.035, 0.035)})


## 从下一个拍点起，后面排好的全部撤掉重排（精怪倒下、发狂）
func _cut() -> float:
	var from := maxf(now + 0.04, luogu.written_time() + 0.01)
	var bar := _bar_at(from)
	var cut := _next_bar_t
	if not bar.is_empty():
		var k := ceilf((from - bar.t0) / bar.beat)
		cut = bar.t0 + k * bar.beat
	cut = minf(cut, _next_bar_t)
	luogu.cancel_after(cut - 0.001)
	bars = bars.filter(func(b: Dictionary) -> bool: return b.t0 < cut - 0.001)
	notes = notes.filter(func(n: Dictionary) -> bool: return n.t < cut - 0.001 or n.done)
	glyphs = glyphs.filter(func(g: Dictionary) -> bool: return g.t < cut - 0.001)
	_next_bar_t = cut
	_queue.clear()
	return cut


func _bar_at(t: float) -> Dictionary:
	var found := {}
	for b in bars:
		if b.t0 <= t:
			found = b
		else:
			break
	return found


func _beat_phase() -> float:
	var b := _bar_at(now)
	if b.is_empty():
		return 0.5
	return fposmod((now - b.t0) / b.beat, 1.0)


# ================================================================ 每帧

func _process(delta: float) -> void:
	if state != "title":
		luogu.advance(delta)
	now = luogu.time()
	if state == "play":
		_schedule()
		_auto_judge()
		if auto:
			_bot()
		_check_hints()
	bigness = move_toward(bigness, 1.0 if big else 0.0, delta / 0.16)
	_flash = maxf(0.0, _flash - delta * 5.0)
	_shake = maxf(0.0, _shake - delta * 2.5)
	_drive_hero()
	popups = popups.filter(func(p: Dictionary) -> bool: return now - p.t0 < p.life)
	fx = fx.filter(func(f: Dictionary) -> bool: return now - f.t0 < 0.7)
	var cut_old := now - 3.0
	notes = notes.filter(func(n: Dictionary) -> bool: return n.t > cut_old)
	glyphs = glyphs.filter(func(g: Dictionary) -> bool: return g.t > cut_old)
	_place_layers()
	for l in [_back, _scenery, _foe_layer, _hero_layer, _fx_layer, _front]:
		l.queue_redraw()
	if state == "win" and _end_t < 0.0 and bars.size() > 0 and now > bars[-1].t0 + 1.4:
		_end_t = now
		_settle(true)
	# 机器人跑路线图时，结算看两秒半就自己回地图
	if auto and village != "":
		var end_at := _end_t if state == "win" else (_dim_t if state == "fail" else -1.0)
		if end_at >= 0.0 and now - end_at > 2.5:
			_leave()
	if _cap_dir != "":
		_capture()
	if _debug and state == "play" and int(now / 2.0) != int((now - delta) / 2.0):
		print("t=%.2f written=%.2f fps=%d lamps=%d act=%d" % [now, luogu.written_time(), Engine.get_frames_per_second(), lamps, act])


func _capture() -> void:
	if village != "":
		# 跑路线图：帧号跨场景接着数，地图那边决定什么时候收工
		TourState.capture(get_viewport(), _cap_dir, _cap_every)
		return
	if _frame % _cap_every == 0 and _frame > 2:
		RenderingServer.force_draw(false)
		var img := get_viewport().get_texture().get_image()
		if _cap_every == 1:
			img.save_jpg("%s/%05d.jpg" % [_cap_dir, _frame], 0.88)
		else:
			img.save_png("%s/%05d.png" % [_cap_dir, _frame])
	_frame += 1
	var done := (state != "play" and _end_t >= 0.0 and now - _end_t > 2.5) or (state == "fail" and now - _dim_t > 4.0)
	if done or now > _cap_to:
		# 录下来的锣鼓混成一条音轨，和帧对齐（第 k 帧 ≈ 第 k/fps 秒）
		luogu.render_to_file(luogu.sound_log, now + 0.5, _cap_dir + "/audio.wav")
		get_tree().quit()


func _place_layers() -> void:
	var shake := Vector2(sin(now * 83.0), cos(now * 71.0)) * _shake * 7.0
	_clip.position = stage.position + shake
	# 离灯：以脚上方一点为中心放大，脚沉到台口下面去，头顶往上顶
	var s := lerpf(1.0, BIG_SCALE, _ease(bigness))
	var anchor := Vector2(hero_x + 30.0, floor_y - HERO_HEIGHT * 0.38) - stage.position
	_hero_layer.scale = Vector2(s, s)
	_hero_layer.position = anchor * (1.0 - s) - stage.position * s
	_hero_mat.set_shader_parameter("blur", bigness * 6.0 * density / s * 1.6)
	_hero_mat.set_shader_parameter("shade", bigness * 0.42)
	_hero_mat.set_shader_parameter("flash", _hero_flash())
	var fs := _foe_scale()
	var foe_anchor := Vector2(foe_x - 20.0, floor_y - acts[_shown_act()].height * 0.35) - stage.position
	_foe_layer.scale = Vector2(fs, fs)
	_foe_layer.position = foe_anchor * (1.0 - fs) - stage.position * fs
	_foe_mat.set_shader_parameter("blur", (fs - 1.0) / 0.6 * 6.0 * density)
	_foe_mat.set_shader_parameter("shade", (fs - 1.0) / 0.6 * 0.38)
	_foe_mat.set_shader_parameter("flash", clampf(1.0 - (now - foes[_shown_act()].hit_t) / 0.1, 0.0, 1.0) * 0.3)


func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


func _hero_flash() -> float:
	return clampf(1.0 - (now - _hurt_t) / 0.15, 0.0, 1.0) * 0.5


func _foe_scale() -> float:
	var i := _shown_act()
	if acts[i].has("rage_bpm") and rage:
		return lerpf(1.0, 1.6, clampf((now - _rage_t) / 0.5, 0.0, 1.0)) if foes[i].dead_at < 0.0 else 1.6
	return 1.0


var _rage_t := -9.0


func _shown_act() -> int:
	var b := _bar_at(now)
	return int(b.act) if not b.is_empty() else 0


func _drive_hero() -> void:
	var since_slash := now - _slash_t
	var since_hurt := now - _hurt_t
	if since_hurt < 0.45:
		hero.drive(&"hurt", since_hurt / 0.45, 0.0, false, [])
	elif since_slash < 0.3:
		hero.drive(&"attack", since_slash / 0.3, 0.0, false, [0.32])
	else:
		hero.drive(&"", 0.0, 0.0, false, [])


# ================================================================ 判定

func _tap() -> void:
	if state == "title":
		_begin()
		return
	if state in ["win", "fail"]:
		var end_at := _end_t if state == "win" else _dim_t
		if end_at >= 0.0 and now - end_at > 1.0:
			_leave()
		return
	var best := {}
	var best_d := WIN_OK
	for n in notes:
		if n.done:
			continue
		var d: float = absf(n.t - now)
		if d <= best_d:
			best_d = d
			best = n
	if best.is_empty():
		_press["stray"] = true
		return
	_press["stray"] = false
	var grade := "准" if best_d <= WIN_PERFECT else "好"
	best.done = true
	best.grade = grade
	if best.kind == "hit":
		_strike(grade)
	else:
		_guard(best, grade)


func _strike(grade: String) -> void:
	var f: Dictionary = foes[act]
	if f.dead_at >= 0.0:
		return
	var dmg := 2 if grade == "准" else 1
	if bigness > 0.5:
		dmg *= 3
	if now < mantang_until:
		dmg *= 2
	if acts[act].get("bane", false):
		dmg = int(ceil(dmg * 1.5))
	f.hp = maxi(0, int(f.hp) - dmg)
	f.hit_t = now
	_slash_t = now
	tally[grade] += 1
	_combo_up()
	_add_cheer(5.0 if grade == "准" else 2.0)
	var target := _foe_center()
	if bigness > 0.5:
		luogu.now("boom", 0.9)
		_shake = maxf(_shake, 0.7)
		fx.append({"kind": "slash", "pos": target, "t0": now, "size": 1.0})
		fx.append({"kind": "crit", "pos": target + Vector2(0, 40), "t0": now, "size": 1.0})
	else:
		luogu.now("cang", 0.95 if grade == "准" else 0.6)
		fx.append({"kind": "hit", "pos": target + Vector2(randf_range(-14, 14), randf_range(-20, 20)), "t0": now, "size": 1.0})
	_popup(grade, Vector2(hero_x + 10, floor_y - HERO_HEIGHT * (1.9 if bigness > 0.5 else 1.08)),
		GOLD if grade == "准" else Color(0.95, 0.9, 0.8), 30 if grade == "准" else 24)
	if dmg >= 6:
		_popup("×%d" % (dmg / (2 if grade == "准" else 1)), target + Vector2(30, -70), VERMILION, 26)
	if f.hp <= 0:
		_kill()
	elif acts[act].has("rage_bpm") and not rage and f.hp <= acts[act].hp / 2:
		_enrage()


func _guard(n: Dictionary, grade: String) -> void:
	if bigness > 0.5:
		# 影子太大太糊，挡不住
		n.grade = "难挡"
		_take_hit(n)
		_popup("影大难挡", Vector2(hero_x + 10, floor_y - HERO_HEIGHT * 1.9), VERMILION, 24)
		return
	var f: Dictionary = foes[act]
	f.parried_t = now
	_parry_t = now
	_slash_t = now
	tally["挡"] += 1
	_combo_up()
	_add_cheer(6.0 if grade == "准" else 3.0)
	luogu.now("clang", 1.0)
	fx.append({"kind": "spark", "pos": Vector2((hero_x + foe_x) * 0.5 + 10, floor_y - HERO_HEIGHT * 0.62), "t0": now, "size": 1.0})
	_popup("挡！" if grade == "准" else "挡", Vector2(hero_x + 10, floor_y - HERO_HEIGHT * 1.08), GOLD, 28)
	if grade == "准" and f.dead_at < 0.0:
		f.hp = maxi(0, int(f.hp) - 1)
		if f.hp <= 0:
			_kill()


func _auto_judge() -> void:
	for n in notes:
		if n.done or now <= n.t + WIN_OK:
			continue
		n.done = true
		if foes[n.act].dead_at >= 0.0:
			continue
		if n.kind == "hit":
			n.grade = "漏"
			tally["漏"] += 1
			_break_combo()
			_add_cheer(-3.0)
			_popup("漏", Vector2(hero_x + 10, floor_y - HERO_HEIGHT * 1.08), Color(0.75, 0.68, 0.6), 24)
		else:
			n.grade = "中"
			_take_hit(n)


func _take_hit(n: Dictionary) -> void:
	var loss := 2 if rage and acts[n.act].has("rage_bpm") else 1
	lamps = maxi(0, lamps - loss)
	_hurt_t = now
	_shake = 1.0
	_break_combo()
	_add_cheer(-8.0)
	luogu.now("thud", 1.0)
	_popup("灭%s盏灯" % ("两" if loss == 2 else "一"), Vector2(hero_x, floor_y - HERO_HEIGHT * 1.15), VERMILION, 22)
	if lamps <= 0:
		_fail()


func _combo_up() -> void:
	combo += 1
	best_combo = maxi(best_combo, combo)
	var tier := mini(3, combo / 12)
	if tier > _tempo_tier:
		_tempo_tier = tier
		_say("锣鼓渐急", 1.5)


func _break_combo() -> void:
	combo = 0
	_tempo_tier = 0


func _add_cheer(v: float) -> void:
	if v > 0.0 and village != "":
		v *= TourState.cheer_rate()
	cheer = clampf(cheer + v, 0.0, 100.0)
	if cheer >= 100.0:
		cheer = 0.0
		var b := _bar_at(now)
		var beat: float = b.beat if not b.is_empty() else 0.6
		mantang_until = now + MANTANG_BARS * 4.0 * beat
		lamps = mini(max_lamps, lamps + 1)
		luogu.now("cheer", 1.0)
		_banner("满堂彩", "伤害翻倍 · 添一盏灯", now)
		_flash = 1.0
	if v > 0.0 and randf() < 0.55:
		_audience_hao()


func _audience_hao() -> void:
	var x := randf_range(30.0, W - 30.0)
	var y := stage.end.y + randf_range(28.0, 70.0)
	_popup("好", Vector2(x, y), Color(1.0, 0.86, 0.55, 0.9), 20, 0.7)


func _stray() -> void:
	tally["乱"] += 1
	_break_combo()
	_add_cheer(-2.0)
	_popup("乱", Vector2(hero_x + 10, floor_y - HERO_HEIGHT * 1.08), Color(0.7, 0.6, 0.55), 22)


func _kill() -> void:
	var f: Dictionary = foes[act]
	f.dead_at = now
	for n in notes:
		if n.act == act and not n.done:
			n.done = true
	_cut()
	if act == acts.size() - 1:
		_queue = ["siji", "final"]
		state = "win"
		# win 之后锣鼓还要打完四击头和亮相，所以排程照走一会
		_schedule_tail()
	else:
		_queue = ["siji", "liang", "enter"]
	_banner("%s 伏法" % acts[act].name, "", now + 0.1)


func _schedule_tail() -> void:
	while not _queue.is_empty():
		_bar(_queue.pop_front())


func _enrage() -> void:
	rage = true
	_rage_t = now
	_cut()
	_queue = ["rage"]
	_banner("%s离灯" % acts[act].name, "它的影子压过来了", now)
	_hint("%s离灯了：急急风，挡不住要灭两盏灯" % acts[act].name, 6.0)


func _fail() -> void:
	state = "fail"
	_dim_t = now
	luogu.cancel_after(now)
	luogu.now("dim", 1.0)
	_banner("灯灭了", "这折演砸了", now)
	_settle(false)


# ================================================================ 提示

func _check_hints() -> void:
	var b := _bar_at(now)
	if b.is_empty():
		return
	var key := "%s:%d" % [b.kind, b.act]
	if _hints_seen.has(key):
		return
	_hints_seen[key] = true
	# 教学提示每样只教一次（跟着存档走：路线图上第二个村子就不再教出招）
	var seen: Dictionary = TourState.load_data().seen if village != "" else _local_seen
	var teach := func(id: String, text: String, seconds: float) -> bool:
		if seen.has(id):
			return false
		seen[id] = true
		_hint(text, seconds)
		return true
	if b.kind == "enter":
		var names := ["第一场", "第二场", "第三场", "第四场"]
		_banner("%s · %s" % [names[mini(b.act, 3)], acts[b.act].name], acts[b.act].qupai, now)
		if not teach.call("strike", "金点「打」到线上时点屏幕：出招，点准了锣才响", 7.0):
			if b.act >= 1 and not teach.call("big", "上划：离灯 —— 影子变大，一刀顶三刀", 6.0):
				if b.act >= 1:
					teach.call("mantang", "叫好攒满就是满堂彩：添灯，伤害翻倍", 6.0)
	elif b.kind in ["M", "M2"]:
		if not teach.call("guard", "它要出招了 —— 红点「挡」到线上时点：格挡", 5.0):
			if seen.has("big"):
				teach.call("unbig", "影子大了挡不住 —— 它出招前下划，贴回幕上", 5.0)


func _grade() -> String:
	var total: int = tally["准"] + tally["好"] + tally["漏"] + tally["挡"]
	var acc := float(tally["准"] + tally["挡"] + tally["好"] * 0.6) / maxf(1.0, total + tally["乱"] * 0.5)
	return "满堂彩" if acc >= 0.88 and lamps >= 3 else ("叫好连连" if acc >= 0.7 else "台下稀落")


## 演完：路线图来的就掉碎片、记存档
func _settle(win: bool) -> void:
	if village == "":
		result = {"grade": _grade(), "drops": {}, "goals": []}
		return
	var kills: Array = []
	for i in acts.size():
		if foes[i].dead_at >= 0.0:
			kills.append(acts[i].id)
	result = TourState.finish(village, win, _grade(), kills)


func _leave() -> void:
	if village != "":
		get_tree().change_scene_to_file("res://prototype/yizhe/tour.tscn")
	else:
		get_tree().reload_current_scene()


func _hint(text: String, seconds: float) -> void:
	hint = text
	hint_until = now + seconds


func _say(text: String, seconds: float) -> void:
	_popup(text, Vector2(W * 0.5, stage.position.y + 64), GOLD, 22, seconds)


func _banner(title: String, sub: String, t: float) -> void:
	banner = title
	banner_sub = sub
	banner_t = t


func _popup(text: String, pos: Vector2, color: Color, size: int, life := 0.6) -> void:
	popups.append({"text": text, "pos": pos, "t0": now, "life": life, "color": color, "size": size})


# ================================================================ 输入

func _unhandled_input(event: InputEvent) -> void:
	if auto:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE, KEY_J, KEY_K, KEY_ENTER:
				_press = {"pos": Vector2.ZERO, "t": now, "key": true}
				_tap()
			KEY_W, KEY_UP:
				_set_big(true)
			KEY_S, KEY_DOWN:
				_set_big(false)
			KEY_R:
				get_tree().reload_current_scene()
		return
	var pressed := false
	var released := false
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch:
		pressed = event.pressed
		released = not event.pressed
		pos = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# 手机上一次触摸还会模拟出一次鼠标点击，别算两下
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		pressed = event.pressed
		released = not event.pressed
		pos = event.position
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		if not _press.is_empty() and not _press.get("swiped", false):
			var dy: float = event.position.y - _press.pos.y
			if absf(dy) > 34.0:
				_press.swiped = true
				_set_big(dy < 0.0)
		return
	if pressed:
		_press = {"pos": pos, "t": now, "swiped": false}
		_tap()
	elif released and not _press.is_empty():
		# 落空的那一下要是变成了上划下划，就不算乱点
		if _press.get("stray", false) and not _press.get("swiped", false) and state == "play":
			_stray()
		_press = {}


func _set_big(on: bool) -> void:
	if state != "play" or big == on:
		return
	big = on
	luogu.now("qi" if on else "tai", 0.5)


func _bot() -> void:
	for n in notes:
		if n.done or now < n.bot:
			continue
		if n.get("skip", false):
			continue
		# 偶尔漏一下，看看灭灯、断连击的样子
		if randf() < 0.07:
			n.skip = true
			continue
		_press = {"pos": Vector2.ZERO, "t": now}
		_tap()
		break
	# 离灯、贴幕：下一个要挡的点在半拍内就贴幕，否则（第二场起）离灯打
	var next := {}
	for n in notes:
		if not n.done and n.t > now - 0.02:
			if next.is_empty() or n.t < next.t:
				next = n
	if next.is_empty():
		return
	var guard_soon := false
	for n in notes:
		if not n.done and n.kind == "guard" and n.t - now < 0.55 and n.t > now - 0.1:
			guard_soon = true
	if guard_soon:
		_set_big(false)
	elif act >= 1 and next.kind == "hit" and next.t - now < 0.5:
		_set_big(true)


# ================================================================ 画

func _foe_center() -> Vector2:
	return Vector2(foe_x - 10.0, floor_y - acts[act].height * 0.5)


func _draw_back(c: Node2D) -> void:
	c.draw_rect(Rect2(0, 0, W, H), Color(0.07, 0.045, 0.035))
	# 台框外的木色
	var frame := stage.grow(12.0)
	c.draw_rect(frame, Color(0.24, 0.07, 0.04))
	c.draw_rect(frame.grow(-4.0), Color(0.36, 0.1, 0.05), false, 2.0)


func _light() -> float:
	var l := lerpf(0.42, 1.0, float(lamps) / max_lamps)
	if state == "title":
		l = 0.55
	if state == "fail":
		l *= clampf(1.0 - (now - _dim_t) / 1.6, 0.18, 1.0)
	# 油灯一跳一跳
	l *= 1.0 + 0.025 * sin(now * 13.0) + 0.02 * sin(now * 7.3 + 1.0)
	if now < mantang_until:
		l *= 1.08
	l += _flash * 0.12
	return l


func _draw_screen(c: Node2D) -> void:
	var light := _light()
	var lamp := Vector2(stage.get_center().x, stage.position.y + stage.size.y * 0.46)
	var reach := stage.size.length() * 0.6
	# 幕布：灯在幕后正中，越往四边越暗
	var step := 8.0
	var y := stage.position.y
	while y < stage.end.y:
		var x := stage.position.x
		while x < stage.end.x:
			var d := (Vector2(x + step * 2.0, y + step * 0.5) - lamp).length() / reach
			var col := Color(1.0, 0.82, 0.5).lerp(Color(0.62, 0.3, 0.11), clampf(d * 1.05, 0.0, 1.0))
			col = col.lerp(Color(0.2, 0.08, 0.03), clampf(d - 0.72, 0.0, 1.0) * 1.8)
			if now < mantang_until:
				col = col.lerp(Color(1.0, 0.62, 0.3), 0.12)
			c.draw_rect(Rect2(x, y, step * 4.0, step), Color(col.r * light, col.g * light, col.b * light))
			x += step * 4.0
		y += step
	# 布纹
	var gx := stage.position.x + 9.0
	while gx < stage.end.x:
		c.draw_line(Vector2(gx, stage.position.y), Vector2(gx, stage.end.y), Color(0.45, 0.2, 0.06, 0.05), 2.0)
		gx += 23.0
	# 景片：石桥压在台口上，柳枝从左上垂下来
	var bw := stage.size.x * 1.02
	var bh := bw * ground_tex.get_height() / ground_tex.get_width()
	# 高的景片（房子、亭子、松）别占满整个幕，压到幕高的四成
	if bh > stage.size.y * 0.42:
		bh = stage.size.y * 0.42
		bw = bh * ground_tex.get_width() / ground_tex.get_height()
	var tint := Color(0.82 * light, 0.66 * light, 0.5 * light, 0.72)
	c.draw_texture_rect(ground_tex, Rect2(stage.get_center().x - bw * 0.5, floor_y - bh + 14.0, bw, bh), false, tint)
	if hang_tex != null:
		var ww := stage.size.x * 0.5
		var wh := ww * hang_tex.get_height() / hang_tex.get_width()
		c.draw_texture_rect(hang_tex, Rect2(stage.position.x - 18.0, stage.position.y - 30.0, ww, wh), false,
			Color(0.8 * light, 0.72 * light, 0.55 * light, 0.75))


func _draw_hero(c: Node2D) -> void:
	if state == "title":
		return
	var ph := _beat_phase()
	var bob := pow(1.0 - ph, 5.0) * 5.0 if state == "play" else 0.0
	var feet := Vector2(hero_x, floor_y - bob)
	# 挨打往后一挫
	var since_hurt := now - _hurt_t
	if since_hurt < 0.4:
		feet.x -= 18.0 * (1.0 - since_hurt / 0.4)
	var light := _light()
	hero.draw(c, feet, 1.0, Color(light, light, light, 1.0 - bigness * 0.08))


func _draw_foe(c: Node2D) -> void:
	if state == "title":
		return
	var i := _shown_act()
	var a: Dictionary = acts[i]
	var f: Dictionary = foes[i]
	var b := _bar_at(now)
	if b.is_empty():
		return
	var tex: CanvasTexture = _atlases[a.art]
	var h: float = a.height
	var px := h / ART_HEIGHT
	var pos := Vector2(foe_x, floor_y)
	var frame := 7
	var alpha := 1.0
	var tilt := 0.0
	var ph := _beat_phase()
	# 开场锣鼓时还没上场
	if b.kind in ["kai1", "kai2", "siji", "liang"] and f.dead_at < 0.0:
		return
	# 上场：从右边走进来
	if b.kind == "enter" and f.dead_at < 0.0:
		var u := clampf((now - b.t0) / (b.beat * 3.6), 0.0, 1.0)
		pos.x = lerpf(stage.end.x + 120.0, foe_x, _ease(u))
		frame = int((now - b.t0) / (b.beat * 0.5)) % 4 if u < 1.0 else 7
	elif f.dead_at >= 0.0:
		var age: float = now - f.dead_at
		frame = 8 + clampi(int(age / 0.16), 0, 3)
		alpha = clampf(1.0 - (age - 0.9) / 0.6, 0.0, 1.0)
		if alpha <= 0.0:
			return
	else:
		# 找最近的出招
		var strike := {}
		for n in notes:
			if n.act == i and n.kind == "guard" and n.t > now - 0.4 and n.t < now + b.beat * 2.2:
				if strike.is_empty() or n.t < strike.t:
					strike = n
		pos.y -= pow(1.0 - ph, 4.0) * 7.0
		tilt = sin(now * 3.1) * 0.02
		if not strike.is_empty():
			var dt: float = now - strike.t
			if dt < 0.0:
				# 蓄力：往后仰，越近越抖
				frame = 4
				var near := clampf(1.0 + dt / (b.beat * 1.5), 0.0, 1.0)
				pos.x += 14.0 * near + sin(now * 60.0) * 2.5 * near * near
			elif dt < 0.13:
				frame = 5
				pos.x -= 70.0 * (1.0 - dt / 0.13 * 0.3)
			elif dt < 0.38:
				frame = 6
				pos.x -= 70.0 * (1.0 - (dt - 0.13) / 0.25)
		var since_hit: float = now - f.hit_t
		if since_hit < 0.22:
			pos.x += 16.0 * (1.0 - since_hit / 0.22)
			tilt += 0.08 * (1.0 - since_hit / 0.22)
		var since_parry: float = now - f.parried_t
		if since_parry < 0.35:
			pos.x += 34.0 * (1.0 - since_parry / 0.35)
			frame = 6
	var light := _light()
	c.draw_set_transform(pos, tilt, Vector2(-px, px))
	var cell := CELL * TEXEL
	var region := Rect2(Vector2(frame % 4, frame / 4) * cell, cell)
	c.draw_texture_rect_region(tex, Rect2(-PIVOT, CELL), region, Color(1.12 * light, 1.06 * light, 0.98 * light, alpha))
	c.draw_set_transform(Vector2.ZERO)


func _draw_fx(c: Node2D) -> void:
	for f in fx:
		var u: float = (now - f.t0) / 0.7
		match f.kind:
			"hit":
				var frames := 10
				var k := clampi(int((now - f.t0) * 30.0), 0, frames - 1)
				var cell := Vector2(113, 79) * 2.0
				var px := 1.6
				c.draw_texture_rect_region(_hit_tex, Rect2(f.pos - Vector2(35, 64) * px, Vector2(113, 79) * px),
					Rect2(Vector2(k * cell.x, 0), cell), Color(1.1, 1.0, 0.9))
			"crit":
				var k := clampi(int((now - f.t0) * 15.0), 0, 6)
				var cell := Vector2(178, 135) * 2.0
				var px := 2.0
				c.draw_texture_rect_region(_crit_tex, Rect2(f.pos - Vector2(78, 105) * px, Vector2(178, 135) * px),
					Rect2(Vector2(k * cell.x, 3 * cell.y), cell), Color(1.1, 1.0, 0.9))
			"slash":
				var a := clampf(1.0 - u * 1.6, 0.0, 1.0)
				var size := Vector2(300, 202) * (1.0 + u * 0.4)
				c.draw_set_transform(f.pos, -0.3 + u * 0.5, Vector2.ONE)
				c.draw_texture_rect(_slash_tex, Rect2(-size * 0.5, size), false, Color(1, 1, 1, a))
				c.draw_set_transform(Vector2.ZERO)
			"spark":
				var a := clampf(1.0 - u * 2.5, 0.0, 1.0)
				for k in 10:
					var ang := k * TAU / 10.0 + 0.3
					var r0 := 8.0 + u * 60.0
					var r1 := r0 + 22.0 * (1.0 - u)
					c.draw_line(f.pos + Vector2(cos(ang), sin(ang)) * r0, f.pos + Vector2(cos(ang), sin(ang)) * r1,
						Color(1.0, 0.92, 0.6, a), 3.0)
				c.draw_circle(f.pos, 14.0 * (1.0 - u), Color(1.0, 0.97, 0.85, a))


func _draw_front(c: Node2D) -> void:
	var light := _light()
	# 台口横木：压住影人的脚和离灯时沉下去的大影子
	var sill := Rect2(stage.position.x - 12.0, floor_y, stage.size.x + 24.0, stage.end.y - floor_y + 12.0)
	c.draw_rect(sill, Color(0.2, 0.07, 0.035))
	c.draw_line(Vector2(sill.position.x, floor_y), Vector2(sill.end.x, floor_y), Color(0.55, 0.26, 0.08) * light, 2.5)
	_draw_valance(c, light)
	_draw_audience(c, light)
	_draw_top(c)
	_draw_cheer_meter(c)
	_draw_track(c)
	# 连击
	if combo >= 3 and state == "play":
		var s := 1.0 + pow(1.0 - _beat_phase(), 6.0) * 0.12
		_text(c, HEAD, "%d" % combo, Vector2(stage.end.x - 30.0, stage.position.y + 78.0), int(40 * s), GOLD * Color(1, 1, 1, 0.9), true)
		_text(c, FONT, "连", Vector2(stage.end.x - 30.0, stage.position.y + 104.0), 18, GOLD * Color(1, 1, 1, 0.8), true)
	if now < mantang_until:
		_text(c, HEAD, "满堂彩", Vector2(stage.position.x + 52.0, stage.position.y + 70.0), 22, Color(1.0, 0.8, 0.4, 0.9), true)
	for p in popups:
		var u: float = (now - p.t0) / p.life
		var col: Color = p.color
		col.a *= clampf(1.0 - u * u, 0.0, 1.0)
		_text(c, HEAD, p.text, p.pos + Vector2(0, -26.0 * u), p.size, col, true)
	_draw_banner(c)
	_draw_overlay(c)


func _draw_valance(c: Node2D, light: float) -> void:
	# 台楣：红布帷，下沿一排垂穗；底下挂五盏油灯，就是命
	var top := stage.position.y - 14.0
	c.draw_rect(Rect2(stage.position.x - 12.0, top, stage.size.x + 24.0, 30.0), Color(0.5, 0.08, 0.05))
	c.draw_line(Vector2(stage.position.x - 12.0, top + 30.0), Vector2(stage.end.x + 12.0, top + 30.0), Color(0.85, 0.62, 0.25), 2.0)
	var n := 13
	for k in n:
		var x := stage.position.x + (k + 0.5) * stage.size.x / n
		var pts := PackedVector2Array([Vector2(x - 12, top + 30), Vector2(x + 12, top + 30), Vector2(x, top + 44)])
		c.draw_colored_polygon(pts, Color(0.42, 0.06, 0.04))
	for k in max_lamps:
		var x := stage.get_center().x + (k - (max_lamps - 1) * 0.5) * 34.0
		var y := top + 52.0
		c.draw_line(Vector2(x, top + 30), Vector2(x, y - 6), Color(0.3, 0.15, 0.06), 1.5)
		c.draw_colored_polygon(PackedVector2Array([Vector2(x - 9, y - 6), Vector2(x + 9, y - 6), Vector2(x + 5, y + 2), Vector2(x - 5, y + 2)]),
			Color(0.35, 0.18, 0.07))
		if k < lamps:
			var flick := 1.0 + 0.15 * sin(now * 17.0 + k * 2.1)
			c.draw_circle(Vector2(x, y - 12), 11.0 * flick, Color(1.0, 0.7, 0.25, 0.18))
			c.draw_colored_polygon(PackedVector2Array([Vector2(x - 3.5, y - 7), Vector2(x + 3.5, y - 7), Vector2(x, y - 7 - 12.0 * flick)]),
				Color(1.0, 0.82, 0.4))
		else:
			c.draw_circle(Vector2(x, y - 14 - fmod(now * 6.0 + k * 3.0, 8.0)), 2.0, Color(0.5, 0.45, 0.4, 0.35))


func _draw_audience(c: Node2D, light: float) -> void:
	# 台下看戏的人：两排后脑勺，头顶被幕布的光描一道边
	var base := stage.end.y + 12.0
	var rows := [[base + 46.0, 15.0, 9], [base + 84.0, 18.0, 7]]
	var glow := Color(0.55 * light, 0.3 * light, 0.12 * light)
	var r := 0
	for row in rows:
		var y: float = row[0]
		var rad: float = row[1]
		var count: int = row[2]
		for k in count:
			var x := (k + 0.5 + (0.5 if r == 1 else 0.0)) * W / count - (W / count * 0.25 if r == 1 else 0.0)
			var jump := 0.0
			if now < mantang_until or state == "win":
				jump = absf(sin(now * 9.0 + k * 1.7)) * 5.0
			var head := Vector2(x, y - jump)
			c.draw_circle(head + Vector2(0, -2.5), rad, glow)
			c.draw_circle(head, rad, Color(0.05, 0.03, 0.02))
			c.draw_rect(Rect2(x - rad * 1.7, y + rad * 0.6 - jump, rad * 3.4, 40.0), Color(0.05, 0.03, 0.02))
		r += 1


func _draw_top(c: Node2D) -> void:
	_text(c, HEAD, title, Vector2(W * 0.5, 34.0), 22, Color(0.95, 0.84, 0.62), true)
	if state == "title":
		return
	var i := _shown_act()
	var a: Dictionary = acts[i]
	var f: Dictionary = foes[i]
	var b := _bar_at(now)
	var qupai: String = a.qupai
	if not b.is_empty() and b.kind in ["kai1", "kai2"]:
		qupai = "开场锣鼓"
	var bpm := 60.0 / float(b.beat) if not b.is_empty() else 90.0
	_text(c, FONT, "%s    %s · %d" % [a.name, qupai, int(round(bpm))], Vector2(22.0, 64.0), 15, Color(0.85, 0.72, 0.55), false)
	var bar := Rect2(22.0, 74.0, W - 44.0, 7.0)
	c.draw_rect(bar, Color(0.18, 0.08, 0.05))
	var u := float(f.hp) / float(a.hp)
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * u, bar.size.y)), VERMILION)
	if a.has("rage_bpm"):
		c.draw_line(Vector2(bar.position.x + bar.size.x * 0.5, bar.position.y - 2), Vector2(bar.position.x + bar.size.x * 0.5, bar.end.y + 2),
			Color(0.95, 0.8, 0.5, 0.7), 1.5)


func _draw_cheer_meter(c: Node2D) -> void:
	var y := H - 150.0
	_text(c, FONT, "叫好", Vector2(22.0, y + 6.0), 14, Color(0.9, 0.76, 0.5), false)
	var bar := Rect2(62.0, y - 4.0, W - 84.0, 8.0)
	c.draw_rect(bar, Color(0.16, 0.08, 0.05))
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * cheer / 100.0, bar.size.y)), Color(1.0, 0.72, 0.3))
	if hint != "" and now < hint_until:
		var a := clampf((hint_until - now) / 0.5, 0.0, 1.0)
		_text(c, FONT, hint, Vector2(W * 0.5, y + 30.0), 15, Color(1.0, 0.93, 0.78, a), true)


func _draw_track(c: Node2D) -> void:
	var y := H - 62.0
	var x0 := 56.0
	var lane := Rect2(16.0, y - 24.0, W - 32.0, 48.0)
	c.draw_rect(lane, Color(0.12, 0.06, 0.04))
	c.draw_rect(lane, Color(0.45, 0.22, 0.08, 0.6), false, 1.0)
	# 小节线
	for b in bars:
		var bx: float = x0 + (b.t0 - now) * TRACK_SPEED
		if bx > lane.position.x and bx < lane.end.x:
			c.draw_line(Vector2(bx, lane.position.y + 4), Vector2(bx, lane.end.y - 4), Color(0.5, 0.26, 0.1, 0.5), 1.0)
	# 锣鼓经：这一小节打的是哪几下
	for g in glyphs:
		var gx: float = x0 + (g.t - now) * TRACK_SPEED
		if gx < lane.position.x + 4 or gx > lane.end.x - 6:
			continue
		var col := Color(0.85, 0.7, 0.5, 0.75 if g.strong else 0.45)
		_text(c, FONT, g.ch, Vector2(gx, lane.position.y - 8.0), 13, col, true)
	# 判定线
	var pulse := pow(1.0 - _beat_phase(), 4.0) if state == "play" else 0.0
	c.draw_arc(Vector2(x0, y), 18.0 + pulse * 3.0, 0.0, TAU, 32, Color(1.0, 0.85, 0.55, 0.7 + pulse * 0.3), 2.0)
	for n in notes:
		var nx: float = x0 + (n.t - now) * TRACK_SPEED
		if nx < lane.position.x - 20 or nx > lane.end.x + 20:
			continue
		var hit: bool = n.kind == "hit"
		var col := GOLD if hit else VERMILION
		if n.done:
			var age: float = now - n.t
			if n.grade in ["准", "好"]:
				c.draw_arc(Vector2(x0, y), 18.0 + age * 80.0, 0.0, TAU, 32, Color(col.r, col.g, col.b, clampf(0.8 - age * 3.0, 0.0, 1.0)), 2.0)
			continue
		var r := 15.0
		c.draw_circle(Vector2(nx, y), r, col)
		c.draw_arc(Vector2(nx, y), r, 0.0, TAU, 24, Color(0.25, 0.08, 0.03), 1.5)
		_text(c, HEAD, "打" if hit else "挡", Vector2(nx, y + 6.0), 16, INK if hit else Color(1, 0.95, 0.85), true)
	# 影子的状态
	var stance := "离灯" if big else "贴幕"
	_text(c, FONT, "影：%s" % stance, Vector2(W - 52.0, y + 42.0), 13, Color(1.0, 0.6, 0.35) if big else Color(0.75, 0.65, 0.5), true)
	_text(c, FONT, "↑离灯  ↓贴幕", Vector2(80.0, y + 42.0), 12, Color(0.6, 0.5, 0.4), true)


func _draw_banner(c: Node2D) -> void:
	if state == "title":
		_text(c, HEAD, short_title, Vector2(W * 0.5, stage.get_center().y - 10.0), 40, Color(0.25, 0.09, 0.04), true)
		var a := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 300.0)
		_text(c, FONT, "点一下 开锣", Vector2(W * 0.5, stage.get_center().y + 34.0), 18, Color(0.3, 0.12, 0.05, a), true)
		return
	var age := now - banner_t
	if banner == "" or age < 0.0 or age > 2.2:
		return
	var a := clampf(age / 0.15, 0.0, 1.0) * clampf((2.2 - age) / 0.4, 0.0, 1.0)
	var s := 1.0 + 0.25 * clampf(1.0 - age / 0.18, 0.0, 1.0)
	var y := stage.position.y + stage.size.y * 0.3
	_text(c, HEAD, banner, Vector2(W * 0.5, y), int(36 * s), Color(0.3, 0.08, 0.03, a), true)
	if banner_sub != "":
		_text(c, FONT, banner_sub, Vector2(W * 0.5, y + 32.0), 16, Color(0.35, 0.12, 0.05, a), true)


func _draw_overlay(c: Node2D) -> void:
	if state == "win" and _end_t >= 0.0:
		var a := clampf((now - _end_t) / 0.6, 0.0, 1.0)
		c.draw_rect(Rect2(0, 0, W, H), Color(0.05, 0.02, 0.01, 0.72 * a))
		var grade: String = result.get("grade", _grade())
		var cy := H * 0.3
		_text(c, HEAD, "收锣", Vector2(W * 0.5, cy - 70), 22, Color(0.9, 0.75, 0.5, a), true)
		_text(c, HEAD, grade, Vector2(W * 0.5, cy), 46, Color(1.0, 0.8, 0.4, a), true)
		var lines := ["准 %d   好 %d   漏 %d   乱 %d" % [tally["准"], tally["好"], tally["漏"], tally["乱"]],
			"格挡 %d   最长连击 %d" % [tally["挡"], best_combo],
			"剩灯 %d / %d" % [lamps, max_lamps]]
		for k in lines.size():
			_text(c, FONT, lines[k], Vector2(W * 0.5, cy + 54 + k * 28), 17, Color(0.95, 0.88, 0.75, a), true)
		var y := cy + 150.0
		var drops: Dictionary = result.get("drops", {})
		if not drops.is_empty():
			_text(c, HEAD, "村里谢戏", Vector2(W * 0.5, y), 18, Color(0.9, 0.75, 0.5, a), true)
			var keys := drops.keys()
			var span := 84.0
			for k in keys.size():
				var x := W * 0.5 + (k - (keys.size() - 1) * 0.5) * span
				var pop := clampf((now - _end_t - 0.5 - k * 0.25) / 0.25, 0.0, 1.0)
				TourState.draw_frag(c, keys[k], Vector2(x, y + 40.0), 22.0 * (0.6 + 0.4 * pop), a * pop)
				_text(c, FONT, "%s ×%d" % [TourState.FRAGS[keys[k]].name, drops[keys[k]]], Vector2(x, y + 82.0), 13,
					Color(0.95, 0.88, 0.75, a * pop), true)
			y += 110.0
		for g in result.get("goals", []):
			var goal := TourState.goal(g)
			_text(c, HEAD, "图谱收齐：%s" % goal.name, Vector2(W * 0.5, y), 20, Color(1.0, 0.8, 0.4, a), true)
			_text(c, FONT, goal.reward, Vector2(W * 0.5, y + 24.0), 14, Color(0.95, 0.88, 0.75, a), true)
			y += 54.0
		if now - _end_t > 1.0:
			var tip := "点一下 回路线图" if village != "" else "点一下 再演一折"
			_text(c, FONT, tip, Vector2(W * 0.5, H - 60.0), 16, Color(0.9, 0.75, 0.5, a * (0.6 + 0.4 * sin(now * 4.0))), true)
	elif state == "fail":
		var a := clampf((now - _dim_t - 0.8) / 0.8, 0.0, 1.0)
		c.draw_rect(Rect2(0, 0, W, H), Color(0.02, 0.01, 0.0, 0.6 * a))
		_text(c, HEAD, "灯灭了", Vector2(W * 0.5, H * 0.38), 42, Color(0.85, 0.7, 0.5, a), true)
		var tip := "这折演砸了 · 点一下回路线图" if village != "" else "这折演砸了 · 点一下重演"
		_text(c, FONT, tip, Vector2(W * 0.5, H * 0.38 + 44), 17, Color(0.85, 0.7, 0.5, a), true)


func _text(c: Node2D, font: Font, s: String, pos: Vector2, size: int, col: Color, centered: bool) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos - Vector2(w * 0.5 if centered else 0.0, 0.0)
	c.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
