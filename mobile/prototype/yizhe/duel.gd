extends Node2D
## 读招对打：一村一个妖王，一炷香的工夫。看它的架势，从四个动作里挑对的那个。
##
##   挡 —— 它往后一仰要「扑」：扑下来那一下挡住，它被震开，露出破绽
##   闪 —— 它离灯变大、泛红光「危」：挡不住的大招，只能闪；闪过了它扑空，露出大破绽
##   刺 —— 它蹲下「蓄」力：刺一下打断它，它也会露破绽；不打断就是一记挡不住的震地
##   砍 —— 它露「隙」（破绽）时砍，伤害最高；它好好架着的时候砍，会被弹开
##
## 皮影动作慢，每一招都从起手到落下有一两拍，看清了再按。半血以后它会急，多出假扑和连扑。
## 一炷香（两分钟）烧完它还没倒，这折就草草收场，评价降一档、不掉它的碎片。
##
##   godot --path mobile res://prototype/yizhe/duel.tscn                       # 开窗口打（A 挡 S 闪 J 砍 K 刺）
##   godot --path mobile res://prototype/yizhe/duel.tscn -- auto               # 机器人自己打一遍
##   godot --path mobile --fixed-fps 30 res://prototype/yizhe/duel.tscn -- auto cap=<目录> every=15

const Luogu = preload("res://prototype/yizhe/luogu.gd")
const TourState = preload("res://prototype/yizhe/tour_state.gd")
const PuppetHero = preload("res://scripts/puppet_hero.gd")
const SHADOW = preload("res://prototype/yizhe/shadow.gdshader")
const FONT = preload("res://art/fonts/body.ttf")
const HEAD = preload("res://art/fonts/heading.ttf")
const HIT_FX = preload("res://art/piying/fx/hit.png")
const CRIT_FX = preload("res://art/piying/fx/crit.png")
const SLASH_FX = preload("res://art/piying/fx/slash.png")
const MOON_DIR := "res://art/piying/night/"
const MOON_FLOOR := 0.68  # 月夜背景图里地面所在的高度（占图高）

const HERO := "body_f_v2"
const HERO_HEIGHT := 240.0
const CELL := Vector2(160, 96)
const TEXEL := 3.0
const PIVOT := Vector2(80, 76)
const ART_HEIGHT := 64.0
const INK := Color(0.16, 0.06, 0.03)
const GOLD := Color(0.98, 0.78, 0.36)
const VERMILION := Color(0.86, 0.22, 0.12)
const JADE := Color(0.45, 0.85, 0.6)

## 一炷香（秒）
const INCENSE := 120.0
const MANTANG_TIME := 8.0

## 四个动作。挡、闪：按下后 active 秒内生效；砍、刺：按下后 hit 秒打到。busy：整段收势，期间按别的不灵
const ACTIONS := {
	"guard": {"name": "挡", "sub": "接扑", "active": 0.34, "busy": 0.5},
	"dodge": {"name": "闪", "sub": "躲危", "active": 0.4, "busy": 0.56},
	"slash": {"name": "砍", "sub": "打破绽", "hit": 0.16, "busy": 0.42},
	"thrust": {"name": "刺", "sub": "断蓄力", "hit": 0.08, "busy": 0.3},
}
const ORDER := ["guard", "dodge", "slash", "thrust"]

const SKY := Color(0.55, 0.8, 0.95)
const STILL := Color(0.78, 0.8, 0.86)

## 招式。impacts：第几拍落下（可以多下）；heavy：挡不住；tell：头顶亮的字；cue：起手的锣鼓 [拍, 声, 音量]
## answer：该怎么接（机器人照这个打）—— guard 挡 / dodge 闪 / cut 落下时砍 / charge 蓄力时刺 / pierce 刺盾 / wait 别动
## kind：ground 贴地爬过来（落下时砍断）/ shield 结盾（只有刺扎得进）/ wait 它在等（别打它）；length：没有落点的招持续几拍
## grow：离灯变大泛红；reach：落下时身子往前扑多远
const MOVES := {
	# —— 山魈
	"pu": {"tell": "扑", "impacts": [2.0], "heavy": false, "answer": "guard",
		"cue": [[0, "da", 0.85], [1, "da", 0.85]]},
	"lian": {"tell": "扑", "impacts": [2.0, 3.0], "heavy": false, "answer": "guard",
		"cue": [[0, "da", 0.85], [1, "da", 0.85], [2.5, "da", 0.7]]},
	"jia": {"tell": "扑", "impacts": [3.0], "heavy": false, "feint": 2.0, "answer": "guard",
		"cue": [[0, "da", 0.85], [1, "da", 0.85], [2, "tai", 0.6], [2.5, "da", 0.85]]},  # 该落没落：小锣一挑，是假的
	"wei": {"tell": "危", "impacts": [3.0], "heavy": true, "grow": true, "answer": "dodge",
		"cue": [[0, "dong", 0.55], [1, "dong", 0.7], [1.5, "dong", 0.78], [2, "dong", 0.85], [2.25, "dong", 0.89], [2.5, "dong", 0.93], [2.75, "dong", 0.96]]},
	"xu": {"tell": "蓄", "impacts": [3.0], "heavy": true, "charge": true, "reach": 0.0, "answer": "charge",
		"cue": [[0, "qi", 0.6], [0.5, "dong", 0.51], [1, "dong", 0.57], [1.5, "dong", 0.63], [2, "dong", 0.69], [2.33, "dong", 0.73], [2.67, "dong", 0.77]]},
	# —— 藤祟：比山魈快半拍，每个按钮在它身上换个用法
	"chou": {"tell": "抽", "whip": true, "impacts": [2.0], "heavy": false, "reach": 90.0, "answer": "guard",
		"cue": [[0, "da", 0.85], [1, "da", 0.7]]},
	"lianchou": {"tell": "抽", "whip": true, "impacts": [2.0, 3.0], "heavy": false, "reach": 90.0, "answer": "guard",
		"cue": [[0, "da", 0.85], [1, "da", 0.7], [2.5, "da", 0.7]]},
	"jiachou": {"tell": "抽", "whip": true, "impacts": [3.0], "heavy": false, "feint": 2.0, "reach": 90.0, "answer": "guard",
		"cue": [[0, "da", 0.85], [1, "da", 0.7], [2, "tai", 0.6], [2.5, "da", 0.85]]},
	"chan": {"tell": "缠", "impacts": [2.5], "heavy": false, "kind": "ground", "reach": 0.0, "answer": "cut",
		"cue": [[0, "qi", 0.5], [0.5, "qi", 0.35], [1, "qi", 0.55], [1.5, "qi", 0.4], [1.75, "qi", 0.6], [2.0, "qi", 0.5], [2.25, "qi", 0.65]]},
	"juan": {"tell": "卷", "impacts": [3.0], "heavy": true, "grow": true, "answer": "dodge",
		"cue": [[0, "dong", 0.55], [1, "dong", 0.7], [1.5, "dong", 0.78], [2, "dong", 0.85], [2.25, "dong", 0.89], [2.5, "dong", 0.93], [2.75, "dong", 0.96]]},
	"jie": {"tell": "结", "impacts": [], "heavy": false, "kind": "shield", "length": 3.0, "answer": "pierce",
		"cue": [[0, "cai", 0.7], [0.5, "cai", 0.5]]},
	"deng": {"tell": "等", "impacts": [], "heavy": false, "kind": "wait", "length": 4.0, "answer": "wait",
		"cue": [[0, "tai", 0.35]]},  # 锣鼓停了：它在等人
}

## 第一次见到某招时的提示
const TEACH := {
	"pu": ["d_pu", "它往后一仰要「扑」—— 扑下来那一下按「挡」"],
	"wei": ["d_wei", "红光「危」：它离灯变大，挡不住 —— 落下时按「闪」"],
	"xu": ["d_xu", "它蹲下「蓄」力 —— 趁金圈收拢前按「刺」打断"],
	"chou": ["t_chou", "藤条扬起要「抽」—— 抽下来那一下按「挡」"],
	"chan": ["t_chan", "藤蔓贴地爬过来「缠」—— 爬到脚下时按「砍」斩断"],
	"juan": ["t_juan", "红光「卷」：满台的藤卷过来，挡不住 —— 按「闪」"],
	"jie": ["t_jie", "它结起藤盾「结」，砍不进去 —— 用「刺」从缝里扎"],
	"deng": ["t_deng", "它停下来望着河「等」人上船 —— 别打它，陪它等完"],
}

## 妖王。开头几招固定（一招一招教），之后按权重随机；半血后急起来换一张招表
const BOSSES := {
	"shanxiao": {"id": "shanxiao", "name": "山魈", "art": "shanxiao", "height": 232.0, "hp": 160, "bpm": 84.0, "rage_bpm": 92.0,
		"title": "山魈偷柳", "ground": "house", "hang": "willow",
		"opening": ["pu", "pu", "wei", "xu"],
		"moves1": {"pu": 5, "wei": 3, "xu": 3},
		"moves2": {"pu": 3, "wei": 2, "xu": 2, "jia": 3, "lian": 2},
		"rage_sub": "出招更快，还会假扑",
		"rage_teach": ["d_jia", "它会假扑：小锣「台」一挑没扑下来，就再等一下再挡"]},
	## 藤祟：渡口的老艄公，答应等最后一个人上船才解缆。手里一直攥着那根缆绳
	"vine": {"id": "vine", "name": "藤祟", "art": "vine-spirit", "height": 224.0, "hp": 150, "bpm": 82.0, "rage_bpm": 90.0, "teach_gap": 2.2,
		"title": "藤缠渡船", "ground": "reeds", "hang": "willow", "rope": true, "end_word": "解缆",
		"opening": ["chou", "chou", "chan", "jie", "juan", "deng"],
		"moves1": {"chou": 4, "chan": 3, "jie": 2, "juan": 2, "deng": 2},
		"moves2": {"chou": 3, "lianchou": 2, "jiachou": 1, "chan": 3, "jie": 2, "juan": 2, "deng": 2},
		"rage_sub": "抽得更密，还会假抽",
		"rage_teach": ["t_jiachou", "它会假抽：小锣「台」一挑没抽下来，就再等一下再挡"]},
}


class Layer extends Node2D:
	var painter: Callable
	func _draw() -> void:
		painter.call(self)


var luogu: Luogu
var hero: PuppetHero
var _atlas: CanvasTexture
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

var W := 390.0
var H := 844.0
var stage := Rect2()
var floor_y := 0.0
var hero_x := 0.0
var foe_x := 0.0
var density := 1.0
var buttons := {}  # 动作 -> Rect2

# 状态
var state := "title"  # title / intro / fight / win / fail
var now := 0.0
var boss: Dictionary = BOSSES.shanxiao
var village := ""
var title := ""
var short_title := ""
var ground_tex: Texture2D
var bg_tex: Texture2D
var button_tex: Texture2D
var papers := []  # 打中时崩出的碎皮子
var hang_tex: Texture2D
var lamps := 5
var max_lamps := 5
var cheer := 0.0
var mantang_until := -1.0
var rage := false
var timed_out := false
var result := {}
var tally := {"good": 0, "bad": 0, "parry": 0, "dodge": 0, "break": 0, "cut": 0, "pierce": 0, "wait": 0, "chop": 0,
	"hurt": 0, "bounce": 0}
var combo := 0
var best_combo := 0

# 拍子：_grid0 起每 beat 秒一拍，妖的每一招都从拍上起手
var beat := 60.0 / 84.0
var _grid0 := 0.0
var _bg_next := 0.0
var fight_t := -1.0
var _end_t := -1.0
var _dim_t := -1.0

## 妖：state = enter / idle / move / recover / open / dead
var foe := {}
var _opening_i := 0
var _last_move := ""

## 主角：正在做的动作、什么时候按的、忙到什么时候
var act := ""
var act_t := -9.0
var busy_until := -9.0
var _pending := {}  # 砍、刺还没打到的那一下 {action, t}
var _hurt_t := -9.0
var _shake := 0.0
var _flash := 0.0
var _press_t := {}  # 按钮按下的时刻（画按下去的样子）
var _denied_t := {}  # 忙着的时候按了（按钮抖一下）

var popups: Array = []
var fx: Array = []
var hint := ""
var hint_until := -1.0
var banner := ""
var banner_sub := ""
var banner_t := -9.0
var _local_seen := {}

# 机器人与录帧
var auto := false
var _bot_done := {}
var _cap_dir := ""
var _cap_every := 15
var _frame := 0
var _cap_to := 1e9
var _debug := false
var _hp_override := 0  # 测试用：hp=999 打不死，看香尽收场
var _foe_arg := ""  # 单独试玩：foe=vine 打藤祟
var _hero := HERO  # hero=body_f_v3：换一套底身看（没画的装备显示光身）


func _ready() -> void:
	randomize()
	for a in OS.get_cmdline_user_args():
		if a == "auto":
			auto = true
		elif a.begins_with("cap="):
			_cap_dir = a.substr(4)
		elif a.begins_with("every="):
			_cap_every = int(a.substr(6))
		elif a.begins_with("to="):
			_cap_to = float(a.substr(3))
		elif a == "debug":
			_debug = true
		elif a.begins_with("hp="):
			_hp_override = int(a.substr(3))
		elif a.begins_with("foe="):
			_foe_arg = a.substr(4)
		elif a.begins_with("hero="):
			_hero = a.substr(5)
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
	hero = PuppetHero.new(_hero)
	add_child(hero)
	var style := "凤火"
	boss = BOSSES.get(_foe_arg, BOSSES.shanxiao).duplicate(true)
	title = boss.title
	short_title = boss.title
	ground_tex = load("res://art/piying/stage/%s.png" % boss.ground)
	hang_tex = load("res://art/piying/stage/%s.png" % boss.hang) if boss.hang != "" else null
	if TourState.village != "":
		village = TourState.village
		var v: Dictionary = TourState.VILLAGES[village]
		# 这村闹的第一只妖就是妖王；血量按巡演第几趟、第几站加难度
		var tuned: Dictionary = TourState.acts_for(village)[0]
		boss = BOSSES[tuned.id].duplicate(true)
		boss.hp = int(round(float(boss.hp) * float(tuned.hp) / float(TourState.MONSTERS[boss.id].hp)))
		boss.bane = tuned.get("bane", false)
		title = v.title
		short_title = v.title.split(" · ")[1]
		ground_tex = load("res://art/piying/stage/%s.png" % v.ground)
		hang_tex = load("res://art/piying/stage/%s.png" % v.hang) if v.hang != "" else null
		style = TourState.outfit()
		max_lamps = TourState.max_lamps()
		lamps = max_lamps
	var outfit := {}
	for slot in ["armor", "gloves", "boots"]:
		outfit[slot] = PuppetHero.ROOT + _hero + "/gear/%s/%s" % [slot, style]
	hero.wear(outfit)
	hero.fit(HERO_HEIGHT / PuppetHero.SPRITE_HEIGHT, density)
	hero.present()
	var bg_path := MOON_DIR + "bg_%s.png" % boss.id
	bg_tex = load(bg_path) if ResourceLoader.exists(bg_path) else null
	button_tex = load(MOON_DIR + "button.png")
	if _hp_override > 0:
		boss = boss.duplicate(true)
		boss.hp = _hp_override
	_atlas = _smooth(load("res://art/piying/monsters/%s.png" % boss.art))
	_hit_tex = _smooth(HIT_FX)
	_crit_tex = _smooth(CRIT_FX)
	_slash_tex = _smooth(SLASH_FX)
	foe = {"hp": boss.hp, "state": "enter", "move": "", "t0": 0.0, "impacts": [], "done": [], "until": 0.0,
		"next_t": 0.0, "hit_t": -9.0, "parried_t": -9.0, "dead_at": -1.0, "open_kind": "", "result": ""}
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
	var top := 96.0
	floor_y = roundf(H * 0.72)
	stage = Rect2(0.0, top, W, floor_y + 24.0 - top)
	hero_x = stage.position.x + stage.size.x * 0.25
	foe_x = stage.position.x + stage.size.x * 0.72
	# 四个大按钮：左边两个防（左手拇指），右边两个攻（右手拇指）
	var gap := 10.0
	var bw := (W - 32.0 - gap * 3.0) / 4.0
	var bh := 96.0
	var y := H - bh - 34.0
	for k in ORDER.size():
		var extra := 8.0 if k >= 2 else 0.0
		buttons[ORDER[k]] = Rect2(16.0 + k * (bw + gap) + extra - (8.0 if k < 2 else 0.0), y, bw, bh)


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
	_foe_mat.set_shader_parameter("ghost", 1.0)
	_foe_layer.material = _foe_mat
	_front = _layer(self, _draw_front)


func _layer(parent: Node, painter: Callable) -> Layer:
	var l := Layer.new()
	l.painter = painter
	parent.add_child(l)
	return l


# ================================================================ 开锣、拍子

func _begin() -> void:
	state = "intro"
	luogu.start()
	beat = 60.0 / float(boss.bpm)
	_grid0 = 0.4
	# 开场两小节锣鼓，妖在第二小节走上来
	var b := beat
	var t0 := _grid0
	for h in [[0, "da", 0.8], [0.5, "da", 0.8], [1, "cang", 1.0], [2, "cang", 1.0], [2.5, "cai", 0.8], [3, "cang", 1.0],
			[4, "dong", 0.8], [4.5, "dong", 0.6], [5, "dong", 0.8], [5.5, "dong", 0.6], [6, "dong", 0.8], [6.25, "dong", 0.6],
			[6.5, "dong", 0.8], [6.75, "dong", 0.7], [7, "da", 0.8], [7.5, "da", 0.8], [8, "cang", 1.15]]:
		luogu.at(t0 + float(h[0]) * b, h[1], h[2])
	foe.enter_t = t0 + 4.0 * b
	fight_t = t0 + 8.0 * b
	foe.next_t = fight_t + 2.0 * b
	_bg_next = fight_t + b
	_banner(title, "开锣", 0.0)


func _next_beat(after: float) -> float:
	return _grid0 + ceilf((after - _grid0) / beat - 0.001) * beat


## 背景只留很轻的小锣和铙钹，好让妖起手的板鼓「大」听得清
func _schedule_bg() -> void:
	if state != "fight":
		return
	while _bg_next < luogu.written_time() + 0.8:
		var k := int(round((_bg_next - _grid0) / beat))
		if _bg_next >= float(foe.get("quiet_from", 0.0)) and _bg_next < float(foe.get("quiet_until", 0.0)):
			pass  # 它在等人：台上台下都静下来
		elif k % 4 == 0:
			luogu.at(_bg_next, "tai", 0.22)
		elif k % 4 == 2:
			luogu.at(_bg_next, "qi", 0.14)
		_bg_next += beat


## 把 t 以后排好的声音撤掉（蓄力被打断），背景从下一拍接着排
func _cancel_after(t: float) -> void:
	luogu.cancel_after(t)
	_bg_next = _next_beat(maxf(t, luogu.written_time()) + 0.01)


# ================================================================ 每帧

func _process(delta: float) -> void:
	if state != "title":
		luogu.advance(delta)
	now = luogu.time()
	if state == "intro" and now >= fight_t:
		state = "fight"
		foe.state = "idle"
		_banner("%s 上场" % boss.name, "一炷香为限", now)
	if state == "fight":
		_schedule_bg()
		_update_foe()
		_resolve_pending()
		if auto:
			_bot()
		if now - fight_t >= INCENSE:
			_time_up()
	_flash = maxf(0.0, _flash - delta * 5.0)
	_shake = maxf(0.0, _shake - delta * 2.5)
	_drive_hero()
	popups = popups.filter(func(p: Dictionary) -> bool: return now - p.t0 < p.life)
	fx = fx.filter(func(f: Dictionary) -> bool: return now - f.t0 < f.get("life", 0.7))
	for p in papers:
		p.vel += Vector2(0, 520.0) * delta
		p.vel *= 1.0 - 1.8 * delta
		p.pos += p.vel * delta
		p.rot += p.spin * delta
	papers = papers.filter(func(p: Dictionary) -> bool: return now - p.t0 < p.life)
	_place_layers()
	for l in [_back, _scenery, _foe_layer, _hero_layer, _fx_layer, _front]:
		l.queue_redraw()
	if state == "win" and _end_t < 0.0 and now - float(foe.get("end_t", now)) > 1.6:
		_end_t = now
		_settle(true)
	if auto and village != "":
		var end_at := _end_t if state == "win" else (_dim_t if state == "fail" else -1.0)
		if end_at >= 0.0 and now - end_at > 2.5:
			_leave()
	if _cap_dir != "":
		_capture()


func _capture() -> void:
	if village != "":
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
	var done := (state == "win" and _end_t >= 0.0 and now - _end_t > 2.5) or (state == "fail" and now - _dim_t > 4.0)
	if done or now > _cap_to:
		luogu.render_to_file(luogu.sound_log, now + 0.5, _cap_dir + "/audio.wav")
		get_tree().quit()


# ================================================================ 妖的招

func _update_foe() -> void:
	match foe.state:
		"idle":
			# 提前一点排好起手的锣鼓（声音要先推进音频流）
			if luogu.written_time() + 0.05 >= foe.next_t:
				_start_move(_pick_move(), maxf(foe.next_t, _next_beat(luogu.written_time() + 0.02)))
		"move":
			var m: Dictionary = MOVES[foe.move]
			if m.has("length"):
				if now >= foe.t0 + float(m.length) * beat:
					_end_hold()
				return
			for i in foe.impacts.size():
				if not foe.done[i] and now >= foe.impacts[i]:
					foe.done[i] = true
					_impact(i)
					if foe.state != "move":
						return
			if not false in foe.done:
				foe.state = "recover"
				foe.until = foe.impacts[-1] + beat * 0.9
		"recover", "open":
			if now >= foe.until:
				foe.state = "idle"
				foe.open_kind = ""
				# 头几招在教新招式，招与招之间多留点空，好看清提示
				var gap: float = boss.get("teach_gap", 1.1) if _opening_i < boss.opening.size() else (0.6 if rage else 1.1)
				foe.next_t = _next_beat(now + beat * gap)


func _pick_move() -> String:
	if _opening_i < boss.opening.size():
		_opening_i += 1
		return boss.opening[_opening_i - 1]
	var table: Dictionary = boss.moves2 if rage else boss.moves1
	var total := 0
	for k in table:
		total += int(table[k]) if k != _last_move else int(table[k]) / 2
	var r := randi() % maxi(total, 1)
	for k in table:
		r -= int(table[k]) if k != _last_move else int(table[k]) / 2
		if r < 0:
			return k
	return table.keys()[0]


func _start_move(name: String, t0: float) -> void:
	var m: Dictionary = MOVES[name]
	_last_move = name
	if _debug:
		print("%.2f 出招 %s hp=%d" % [t0, name, foe.hp])
	foe.state = "move"
	foe.move = name
	foe.t0 = t0
	foe.impacts = []
	foe.done = []
	foe.result = ""
	foe.pierces = 0
	foe.provoked = false
	foe.cut_t = -9.0
	foe.bound_t = -9.0
	for b in m.impacts:
		foe.impacts.append(t0 + float(b) * beat)
		foe.done.append(false)
	# 每种招起手的锣鼓不一样：扑是两下板鼓，危是越来越紧的堂鼓，蓄是闷着的铙钹加堂鼓，缠是一阵沙沙的铙钹
	for h in m.cue:
		luogu.at(t0 + float(h[0]) * beat, h[1], h[2])
	if m.get("kind", "") == "wait":
		foe.quiet_from = t0 + 0.5 * beat
		foe.quiet_until = t0 + float(m.length) * beat
	if TEACH.has(name):
		_teach(TEACH[name][0], TEACH[name][1], 5.0)


## 第 i 下落下来：看主角这一刻在干什么
func _impact(i: int) -> void:
	var m: Dictionary = MOVES[foe.move]
	var heavy: bool = m.heavy
	var last: bool = i == foe.impacts.size() - 1
	var guarding := act == "guard" and now - act_t <= ACTIONS.guard.active
	var dodging := act == "dodge" and now - act_t <= ACTIONS.dodge.active
	var mid := Vector2((hero_x + foe_x) * 0.5, floor_y - HERO_HEIGHT * 0.6)
	if m.get("charge", false):
		fx.append({"kind": "quake", "pos": Vector2(foe_x, floor_y), "t0": now, "life": 0.6})
		_shake = maxf(_shake, 0.6)
	if m.get("whip", false):
		fx.append({"kind": "whip", "t0": now, "life": 0.32, "parried": guarding})
	if m.get("kind", "") == "ground":
		_impact_ground(last, guarding, dodging)
		return
	if dodging:
		_good("dodge")
		luogu.now("qi", 0.7)
		_popup("闪过", _above_hero(), GOLD, 26)
		_add_cheer(9.0 if heavy else 4.0)
		if heavy and last:
			# 大招扑空：收不住，露出大破绽
			_open("whiff", 2.3)
			_teach("d_open", "它扑空了，露出破绽 —— 快按「砍」", 4.0)
		return
	if guarding and not heavy:
		_good("parry")
		luogu.now("clang", 1.0)
		foe.parried_t = now
		fx.append({"kind": "spark", "pos": mid, "t0": now})
		_popup("挡！", _above_hero(), GOLD, 28)
		_add_cheer(6.0)
		if last:
			_open("parry", 1.7)
			_teach("d_open", "它被震开，露出破绽 —— 快按「砍」", 4.0)
		return
	if guarding and heavy:
		_hurt("挡不住", 1)
		_teach("d_heavy", "红光「危」和震地都挡不住 —— 要按「闪」", 5.0)
		return
	_hurt("", 1)


## 缠：藤爬到脚下。落下前一瞬砍下去就斩断；闪也躲得开，只是不露破绽；挡会被缠住
func _impact_ground(last: bool, guarding: bool, dodging: bool) -> void:
	if act == "slash" and now - act_t <= 0.6:
		_pending = {}
		_good("cut")
		foe.cut_t = now
		luogu.now("cang", 0.9)
		_popup("斩断！", _above_hero(), GOLD, 28)
		_add_cheer(7.0)
		if last:
			_open("cut", 1.8)
			_teach("d_open_cut", "斩断了，它露出破绽 —— 快按「砍」", 4.0)
		return
	if dodging:
		_good("dodge")
		luogu.now("qi", 0.6)
		_popup("跳开", _above_hero(), GOLD, 24)
		_add_cheer(3.0)
		return
	foe.bound_t = now
	_hurt("被缠住" if guarding else "", 1)
	if guarding:
		_teach("t_chan_guard", "「缠」贴着地来，挡不住 —— 爬到脚下时按「砍」斩断", 5.0)


## 没有落点的招收尾：结盾散了；等人等完了，它松一松缆绳
func _end_hold() -> void:
	var m: Dictionary = MOVES[foe.move]
	if m.get("kind", "") == "wait" and not foe.provoked:
		_good("wait")
		luogu.now("cang", 0.8)
		luogu.at(luogu.written_time() + 0.25, "cheer", 0.5)
		_popup("它松了松缆绳", Vector2((hero_x + foe_x) * 0.5, stage.position.y + 110.0), JADE, 24, 1.6)
		_add_cheer(14.0)
		_damage(6)
		if foe.state == "dead":
			return
		_open("loose", 2.6)
		_teach("d_open_wait", "它松了劲，露出破绽 —— 快按「砍」", 4.0)
		return
	foe.state = "recover"
	foe.until = now + beat * 0.5


func _open(kind: String, beats: float) -> void:
	foe.state = "open"
	foe.open_kind = kind
	foe.until = now + beats * beat
	foe.chops = 0


func _hurt(why: String, loss: int) -> void:
	tally.bad += 1
	tally.hurt += 1
	combo = 0
	lamps = maxi(0, lamps - loss)
	_hurt_t = now
	_shake = 1.0
	_add_cheer(-8.0)
	luogu.now("thud", 1.0)
	act = ""
	busy_until = now + 0.35
	_pending = {}
	var msg := "灭一盏灯" if why == "" else "%s · 灭一盏灯" % why
	_popup(msg, _above_hero(), VERMILION, 22, 0.9)
	if lamps <= 0:
		_fail()


func _good(kind: String) -> void:
	tally.good += 1
	tally[kind] += 1
	combo += 1
	best_combo = maxi(best_combo, combo)


# ================================================================ 主角的四个动作

func press(action: String) -> void:
	if state == "title":
		_begin()
		return
	if state in ["win", "fail"]:
		var end_at := _end_t if state == "win" else _dim_t
		if end_at >= 0.0 and now - end_at > 1.0:
			_leave()
		return
	if state != "fight":
		return
	_press_t[action] = now
	if now < busy_until:
		_denied_t[action] = now
		return
	act = action
	act_t = now
	busy_until = now + ACTIONS[action].busy
	match action:
		"slash", "thrust":
			_pending = {"action": action, "t": now + ACTIONS[action].hit}
		"dodge":
			luogu.now("qi", 0.35)


## 砍、刺打到的那一刻：看妖这时候是什么架势
func _resolve_pending() -> void:
	if _pending.is_empty() or now < _pending.t:
		return
	var action: String = _pending.action
	_pending = {}
	var target := _foe_center()
	var m: Dictionary = MOVES[foe.move] if foe.state == "move" and now >= foe.t0 else {}
	var kind: String = m.get("kind", "")
	var charging: bool = m.get("charge", false)
	var winding: bool = not m.is_empty() and not charging and kind in ["", "ground"]
	if kind == "wait":
		# 它在等最后一个人上船，你动了手：它回身就是一鞭
		foe.provoked = true
		luogu.now("cai" if action == "thrust" else "cang", 0.5)
		fx.append({"kind": "thrust" if action == "thrust" else "hit", "pos": target, "t0": now})
		_damage(1)
		if foe.state == "dead":
			return
		foe.quiet_until = now
		_cancel_after(now + 0.02)
		fx.append({"kind": "whip", "t0": now + 0.08, "life": 0.32, "parried": false})
		_hurt("它还手了", 1)
		foe.state = "recover"
		foe.until = now + beat
		_teach("t_deng_hit", "它在等最后一个人上船 —— 这时候动手，它会还手", 5.0)
		return
	if kind == "shield":
		if action == "slash":
			_bounce("砍在藤盾上")
			_teach("t_jie_slash", "藤盾砍不进去 —— 用「刺」从缝里扎", 5.0)
			return
		foe.pierces = int(foe.pierces) + 1
		_good("pierce")
		luogu.now("cai", 0.85)
		fx.append({"kind": "thrust", "pos": target + Vector2(-40, 0), "t0": now})
		_add_cheer(5.0)
		_damage(2)
		if foe.state == "dead":
			return
		if foe.pierces >= 2:
			_cancel_after(now + 0.02)
			_popup("扎破了！", _above_hero(), GOLD, 28)
			_open("break", 1.9)
			_teach("d_open_jie", "藤盾破了，它露出破绽 —— 快按「砍」", 4.0)
		else:
			_popup("扎进去了", _above_hero(), GOLD, 22)
		return
	if kind == "ground" and action == "slash":
		var next_i: int = foe.done.find(false)
		if next_i >= 0 and float(foe.impacts[next_i]) - now < 0.62:
			return  # 这一刀是冲脚下的藤去的，落下那一刻再算
	if action == "thrust":
		if charging:
			# 打断蓄力：后面排好的鼓撤掉，它一个趔趄
			_cancel_after(now + 0.02)
			luogu.now("cai", 0.9)
			_good("break")
			_damage(2)
			_popup("打断！", _above_hero(), GOLD, 28)
			fx.append({"kind": "thrust", "pos": target, "t0": now})
			_add_cheer(8.0)
			_open("break", 1.9)
			_teach("d_open", "打断了，它露出破绽 —— 快按「砍」", 4.0)
			return
		luogu.now("cai", 0.6)
		fx.append({"kind": "thrust", "pos": target, "t0": now})
		_damage(2 if foe.state == "open" else 1)
		return
	# 砍
	if foe.state == "open":
		_good("chop")
		foe.chops = int(foe.get("chops", 0)) + 1
		# 同一个破绽里刀刀递减：头一刀最狠，它慢慢缓过来；扑空露的大破绽每刀多一点
		var dmg: int = [4, 3, 2, 2, 2][mini(int(foe.chops) - 1, 4)] + (1 if foe.open_kind == "whiff" else 0)
		luogu.now("cang", 1.0)
		_shake = maxf(_shake, 0.3)
		fx.append({"kind": "hit", "pos": target + Vector2(randf_range(-14, 14), randf_range(-20, 20)), "t0": now})
		if foe.chops == 1:
			fx.append({"kind": "slash", "pos": target, "t0": now})
		_add_cheer(5.0)
		_damage(dmg)
		return
	if charging:
		_bounce("它蓄着劲，砍不动")
		_teach("d_xu", "它蹲下蓄力时，按「刺」才打得断", 5.0)
		return
	if winding or foe.state == "recover":
		# 抢攻：能砍到，但多半要吃它这一下
		luogu.now("cang", 0.6)
		fx.append({"kind": "hit", "pos": target, "t0": now})
		_damage(2)
		return
	_bounce("被它架住")
	_teach("d_bounce", "它架着的时候砍不进去 —— 等它出招、露破绽", 5.0)


func _bounce(why: String) -> void:
	tally.bad += 1
	tally.bounce += 1
	combo = 0
	luogu.now("clang", 0.55)
	foe.parried_t = now
	busy_until = maxf(busy_until, now + 0.45)
	_add_cheer(-3.0)
	fx.append({"kind": "spark", "pos": _foe_center() + Vector2(-50, 0), "t0": now})
	_popup(why, _above_hero(), Color(0.85, 0.75, 0.65), 20, 0.9)


func _damage(dmg: int) -> void:
	if foe.state == "dead":
		return
	if now < mantang_until:
		dmg *= 2
	if boss.get("bane", false):
		dmg = int(ceil(dmg * 1.5))
	foe.hp = maxi(0, int(foe.hp) - dmg)
	foe.hit_t = now
	# 打中崩出几片碎皮子，打得越重崩得越多
	var at := _foe_center() + Vector2(-30.0, -boss.height * 0.1)
	for k in clampi(2 + dmg / 6, 2, 9):
		papers.append({"pos": at, "vel": Vector2(randf_range(-160, 220), randf_range(-320, -80)), "rot": randf() * TAU,
			"spin": randf_range(-9, 9), "t0": now, "life": randf_range(0.7, 1.1)})
	_popup("-%d" % dmg, _foe_center() + Vector2(randf_range(-20, 20), -boss.height * 0.45), Color(1.0, 0.85, 0.6), 22)
	if foe.hp <= 0:
		_kill()
	elif not rage and foe.hp <= boss.hp / 2:
		_enrage()


func _enrage() -> void:
	rage = true
	# 换拍子：从下一拍起按新的速度
	_grid0 = _next_beat(now)
	beat = 60.0 / float(boss.rage_bpm)
	_bg_next = _next_beat(_bg_next - 0.001)
	luogu.at(maxf(_grid0, luogu.written_time() + 0.02), "boom", 0.9)
	_banner("%s 急了" % boss.name, boss.rage_sub, now)
	_teach(boss.rage_teach[0], boss.rage_teach[1], 6.0)


func _kill() -> void:
	foe.state = "dead"
	foe.dead_at = now
	foe.end_t = now
	_cancel_after(now + 0.02)
	luogu.now("cang", 1.15)
	luogu.at(luogu.written_time() + 0.4, "cheer", 0.9)
	luogu.at(luogu.written_time() + 0.5, "cang", 1.0)
	state = "win"
	_banner("%s %s" % [boss.name, boss.get("end_word", "伏法")], "", now)


func _time_up() -> void:
	timed_out = true
	foe.end_t = now
	_cancel_after(now + 0.02)
	luogu.now("dim", 0.7)
	state = "win"
	foe.state = "idle"
	_banner("香尽", "%s 跑了，这折草草收场" % boss.name, now)


func _fail() -> void:
	state = "fail"
	_dim_t = now
	_cancel_after(now)
	luogu.now("dim", 1.0)
	_banner("灯灭了", "这折演砸了", now)
	_settle(false)


func _add_cheer(v: float) -> void:
	if v > 0.0 and village != "":
		v *= TourState.cheer_rate()
	cheer = clampf(cheer + v, 0.0, 100.0)
	if cheer >= 100.0:
		cheer = 0.0
		mantang_until = now + MANTANG_TIME
		lamps = mini(max_lamps, lamps + 1)
		luogu.now("cheer", 1.0)
		_banner("气势满", "添一盏灯 · 伤害翻倍", now)
		_flash = 1.0
	if v > 0.0 and randf() < 0.6:
		_popup("好", Vector2(randf_range(30.0, W - 30.0), stage.end.y + randf_range(26.0, 66.0)), Color(1.0, 0.86, 0.55, 0.9), 20, 0.7)


# ================================================================ 教学提示：每样只教一次（跟着存档走）

func _teach(id: String, text: String, seconds: float) -> bool:
	var seen: Dictionary = TourState.load_data().seen if village != "" else _local_seen
	if seen.has(id):
		return false
	seen[id] = true
	hint = text
	hint_until = now + seconds
	return true


# ================================================================ 结算

func _grade() -> String:
	var acc := float(tally.good) / maxf(1.0, tally.good + tally.bad)
	var g := "满堂彩" if acc >= 0.85 and lamps >= 3 else ("叫好连连" if acc >= 0.65 else "台下稀落")
	if timed_out:
		g = {"满堂彩": "叫好连连", "叫好连连": "台下稀落"}.get(g, g)
	return g


func _settle(win: bool) -> void:
	if _debug:
		print("结算 win=%s 用时=%.1f 灯=%d %s" % [win, now - fight_t, lamps, tally])
	if village == "":
		result = {"grade": _grade(), "drops": {}, "goals": []}
		return
	var kills: Array = [boss.id] if foe.state == "dead" else []
	result = TourState.finish(village, win, _grade(), kills)


func _leave() -> void:
	if village != "":
		get_tree().change_scene_to_file("res://prototype/yizhe/tour.tscn")
	else:
		get_tree().reload_current_scene()


func _banner(t: String, sub: String, at: float) -> void:
	banner = t
	banner_sub = sub
	banner_t = at


func _popup(text: String, pos: Vector2, color: Color, size: int, life := 0.6) -> void:
	popups.append({"text": text, "pos": pos, "t0": now, "life": life, "color": color, "size": size})


func _above_hero() -> Vector2:
	return Vector2(hero_x + 10, floor_y - HERO_HEIGHT * 1.08)


func _foe_center() -> Vector2:
	return Vector2(foe_x - 10.0, floor_y - boss.height * 0.5)


# ================================================================ 输入

func _unhandled_input(event: InputEvent) -> void:
	if auto:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_A, KEY_1, KEY_LEFT:
				press("guard")
			KEY_S, KEY_2, KEY_DOWN:
				press("dodge")
			KEY_J, KEY_3, KEY_SPACE:
				press("slash")
			KEY_K, KEY_4, KEY_RIGHT:
				press("thrust")
			KEY_R:
				get_tree().reload_current_scene()
		return
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# 手机上一次触摸还会模拟出一次鼠标点击，别算两下
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		pos = event.position
	else:
		return
	if state != "fight":
		press("")
		return
	for a in ORDER:
		if buttons[a].grow(6.0).has_point(pos):
			press(a)
			return


## 机器人：看招应招，偶尔看走眼（一成按错、半成慢半拍），好看看挨打的样子
func _bot() -> void:
	if now < busy_until:
		return
	if foe.state == "open" and (foe.until - now) > 0.25:
		press("slash")
		return
	if foe.state != "move" or now < foe.t0:
		return
	var m: Dictionary = MOVES[foe.move]
	var key := "%f" % foe.t0
	match m.answer:
		"charge":
			if now > foe.t0 + beat * 0.7 and not _bot_done.has(key + "x"):
				_bot_done[key + "x"] = true
				if randf() < 0.85:
					press("thrust")
					return
		"pierce":
			if now > foe.t0 + beat * 0.4 and int(foe.pierces) < 2:
				if not _bot_done.has(key + "p"):
					_bot_done[key + "p"] = randf() < 0.88
					if not _bot_done[key + "p"]:
						press("slash")
						return
				if _bot_done[key + "p"]:
					press("thrust")
			return
		"wait":
			if now > foe.t0 + beat and not _bot_done.has(key + "w"):
				_bot_done[key + "w"] = true
				if randf() < 0.12:
					press("slash")
			return
	for i in foe.impacts.size():
		if foe.done[i]:
			continue
		var k := key + str(i)
		if not _bot_done.has(k):
			_bot_done[k] = {"lead": randf_range(0.06, 0.22), "wrong": randf() < 0.1, "late": randf() < 0.05}
		var plan: Dictionary = _bot_done[k]
		if plan.get("used", false):
			break
		if now >= foe.impacts[i] - plan.lead + (0.3 if plan.late else 0.0):
			plan.used = true
			var right: String = {"guard": "guard", "dodge": "dodge", "cut": "slash", "charge": "dodge"}[m.answer]
			press("guard" if plan.wrong and right != "guard" else right)
		break


# ================================================================ 画：舞台

func _place_layers() -> void:
	var shake := Vector2(sin(now * 83.0), cos(now * 71.0)) * _shake * 7.0
	_clip.position = stage.position + shake
	_hero_mat.set_shader_parameter("flash", clampf(1.0 - (now - _hurt_t) / 0.15, 0.0, 1.0) * 0.5)
	var grow := _foe_grow()
	var anchor := Vector2(foe_x - 20.0, floor_y - boss.height * 0.3) - stage.position
	_foe_layer.scale = Vector2(grow, grow)
	_foe_layer.position = anchor * (1.0 - grow) - stage.position * grow
	_foe_mat.set_shader_parameter("blur", (grow - 1.0) / 0.5 * 5.0 * density)
	_foe_mat.set_shader_parameter("shade", (grow - 1.0) / 0.5 * 0.3)
	_foe_mat.set_shader_parameter("flash", clampf(1.0 - (now - float(foe.hit_t)) / 0.1, 0.0, 1.0) * 0.3)


## 危：它往灯那边退，影子越来越大
func _foe_grow() -> float:
	var g := 1.06 if rage else 1.0
	if foe.get("state", "") == "move" and MOVES[foe.move].get("grow", false) and now >= foe.t0:
		var hit_t: float = foe.impacts[0]
		var u := clampf((now - foe.t0) / (hit_t - foe.t0), 0.0, 1.0)
		var back := clampf(1.0 - (now - hit_t) / 0.35, 0.0, 1.0) if now > hit_t else 1.0
		g += 0.45 * _ease(u) * back
	return g


func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


func _light() -> float:
	var l := lerpf(0.42, 1.0, float(lamps) / max_lamps)
	if state == "title":
		l = 0.55
	if state == "fail":
		l *= clampf(1.0 - (now - _dim_t) / 1.6, 0.18, 1.0)
	l *= 1.0 + 0.025 * sin(now * 13.0) + 0.02 * sin(now * 7.3 + 1.0)
	if now < mantang_until:
		l *= 1.08
	l += _flash * 0.12
	return l


func _draw_back(c: Node2D) -> void:
	c.draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.02, 0.02))
	if bg_tex == null:
		return
	# 铺满整屏，图里的地面对齐 floor_y；灯灭得越多越暗
	var tw := float(bg_tex.get_width())
	var th := float(bg_tex.get_height())
	var s := maxf(W / tw, H / th)
	var pos := Vector2((W - tw * s) * 0.5, floor_y - th * s * MOON_FLOOR)
	var light := minf(_light(), 1.1)
	c.draw_texture_rect(bg_tex, Rect2(pos, Vector2(tw, th) * s), false, Color(light, light, light))


func _draw_screen(c: Node2D) -> void:
	# 女主身后一团暖灯光，把她从暗底里托出来
	var glow := Vector2(hero_x + 10.0, floor_y - HERO_HEIGHT * 0.5)
	var warm := 1.0 + 0.04 * sin(now * 11.0)
	for k in 6:
		var r := (150.0 - k * 22.0) * warm
		c.draw_circle(glow, r, Color(1.0, 0.55, 0.2, 0.035))
	# 地上一道冷月光，脚下站得住
	c.draw_rect(Rect2(0.0, floor_y - 2.0, W, 3.0), Color(0.6, 0.7, 1.0, 0.16))
	# 危招起手：整屏泛红
	var danger := _danger()
	if danger > 0.0:
		c.draw_rect(stage, Color(0.9, 0.05, 0.02, danger * 0.25))
	if now < mantang_until:
		c.draw_rect(stage, Color(1.0, 0.75, 0.3, 0.06))
	_draw_incense(c)


## 危招起手时幕布泛红
func _danger() -> float:
	if foe.get("state", "") not in ["move", "recover"] or not MOVES[foe.move].get("grow", false) or now < foe.t0:
		return 0.0
	var hit_t: float = foe.impacts[0]
	return clampf((now - foe.t0) / (hit_t - foe.t0), 0.0, 1.0) * clampf(1.0 - (now - hit_t) / 0.3, 0.0, 1.0)


## 右上角一炷香：烧到底就收场
func _draw_incense(c: Node2D) -> void:
	var left := 1.0
	if fight_t >= 0.0 and state != "title" and now > fight_t:
		left = clampf(1.0 - (now - fight_t) / INCENSE, 0.0, 1.0)
	var base := Vector2(stage.end.x - 30.0, stage.position.y + 128.0)
	var full := 86.0
	# 香炉
	c.draw_colored_polygon(PackedVector2Array([base + Vector2(-16, 0), base + Vector2(16, 0), base + Vector2(11, 16), base + Vector2(-11, 16)]),
		Color(0.45, 0.3, 0.16, 0.9))
	c.draw_line(base + Vector2(-18, 0), base + Vector2(18, 0), Color(0.7, 0.5, 0.25, 0.9), 3.0)
	var top := base - Vector2(0, full * left)
	c.draw_line(base, top, Color(0.42, 0.2, 0.08, 0.9), 3.0)
	if left > 0.0 and state in ["intro", "fight"]:
		c.draw_circle(top, 3.0, Color(1.0, 0.45, 0.15, 0.6 + 0.4 * sin(now * 9.0)))
		for k in 4:
			var u := fmod(now * 0.5 + k * 0.25, 1.0)
			var p := top + Vector2(sin(u * 7.0 + k) * 6.0 * u, -u * 46.0)
			c.draw_circle(p, 2.0 + u * 3.0, Color(0.35, 0.25, 0.2, 0.25 * (1.0 - u)))
	var secs := int(ceil(left * INCENSE))
	c.draw_rect(Rect2(base + Vector2(-20, 21), Vector2(40, 18)), Color(0.02, 0.02, 0.06, 0.65))
	c.draw_string(FONT, base + Vector2(-14, 34), "%d:%02d" % [secs / 60, secs % 60], HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
		Color(0.95, 0.8, 0.55, 0.9))


func _drive_hero() -> void:
	var since_hurt := now - _hurt_t
	var since := now - act_t
	if since_hurt < 0.45:
		hero.drive(&"hurt", since_hurt / 0.45, 0.0, false, [])
	elif act == "slash" and since < ACTIONS.slash.busy:
		hero.drive(&"attack", since / ACTIONS.slash.busy, 0.0, false, [ACTIONS.slash.hit / ACTIONS.slash.busy])
	elif act == "thrust" and since < ACTIONS.thrust.busy:
		hero.drive(&"attack", since / ACTIONS.thrust.busy, 0.0, false, [ACTIONS.thrust.hit / ACTIONS.thrust.busy])
	else:
		hero.drive(&"", 0.0, 0.0, false, [])


func _hero_offset() -> Vector2:
	var since := now - act_t
	var off := Vector2.ZERO
	if act == "dodge" and since < ACTIONS.dodge.busy:
		var u := since / ACTIONS.dodge.busy
		off = Vector2(-78.0 * sin(PI * u), -26.0 * sin(PI * u))
	elif act == "thrust" and since < ACTIONS.thrust.busy:
		off.x = 46.0 * sin(PI * clampf(since / ACTIONS.thrust.busy, 0.0, 1.0))
	elif act == "slash" and since < ACTIONS.slash.busy:
		off.x = 22.0 * sin(PI * clampf(since / ACTIONS.slash.busy, 0.0, 1.0))
	elif act == "guard" and since < ACTIONS.guard.busy:
		off.x = -8.0
	var since_hurt := now - _hurt_t
	if since_hurt < 0.4:
		off.x -= 22.0 * (1.0 - since_hurt / 0.4)
	return off


func _draw_hero(c: Node2D) -> void:
	if state == "title":
		return
	var feet := Vector2(hero_x, floor_y) + _hero_offset()
	var light := _light()
	var ink := Color(light, light, light, 1.0)
	# 闪：身后拖两道残影
	var since := now - act_t
	if act == "dodge" and since < ACTIONS.dodge.busy:
		for k in [2, 1]:
			hero.draw(c, feet, 1.0, Color(light, light, light, 0.18 + 0.08 * (2 - k)), Vector2(28.0 * k, 6.0 * k))
	hero.draw(c, feet, 1.0, ink)
	# 挡：身前撑开一面扇形的护影
	if act == "guard" and since < ACTIONS.guard.busy:
		var on := since <= ACTIONS.guard.active
		var a := (0.75 if on else 0.25) * clampf(1.0 - (since - ACTIONS.guard.active) / 0.2, 0.25, 1.0)
		var center := feet + Vector2(52.0, -HERO_HEIGHT * 0.58)
		var r := 62.0 * clampf(since / 0.06, 0.4, 1.0)
		c.draw_arc(center, r, -1.15, 1.15, 24, Color(1.0, 0.85, 0.45, a), 5.0)
		c.draw_arc(center, r - 10.0, -1.0, 1.0, 20, Color(1.0, 0.9, 0.6, a * 0.5), 2.5)


func _draw_foe(c: Node2D) -> void:
	if state == "title":
		return
	var px: float = boss.height / ART_HEIGHT
	var pos := Vector2(foe_x, floor_y)
	var frame := 7
	var alpha := 1.0
	var tilt := 0.0
	var squash := 1.0
	var tint := Color(1.12, 1.06, 0.98)
	var face := -1.0  # 图集朝右，翻过来朝左对着主角
	var st: String = foe.state
	var ph := fposmod((now - _grid0) / beat, 1.0)
	if st == "enter":
		var t0: float = foe.get("enter_t", 999.0)
		if now < t0:
			return
		var u := clampf((now - t0) / (beat * 3.6), 0.0, 1.0)
		pos.x = lerpf(stage.end.x + 120.0, foe_x, _ease(u))
		frame = int((now - t0) / (beat * 0.5)) % 4 if u < 1.0 else 7
	elif st == "dead":
		var age: float = now - float(foe.dead_at)
		frame = 8 + clampi(int(age / 0.16), 0, 3)
		alpha = clampf(1.0 - (age - 0.9) / 0.6, 0.0, 1.0)
		if alpha <= 0.0:
			return
	elif timed_out:
		# 香尽：它扭头跑了
		var age: float = now - float(foe.end_t)
		pos.x += age * 260.0
		frame = int(age / 0.12) % 4
		px = -px
	else:
		pos.y -= pow(1.0 - ph, 4.0) * 6.0
		tilt = sin(now * 3.1) * 0.02
		# 最近落下的那一下（招已经收了也算，扑出去的动作要演完）
		var last_hit := -99.0
		if foe.move != "":
			for i in foe.impacts.size():
				if foe.done[i]:
					last_hit = foe.impacts[i]
		var since_strike := now - last_hit
		if since_strike < 0.4:
			frame = 5 if since_strike < 0.14 else 6
			var reach: float = MOVES[foe.move].get("reach", 150.0)
			pos.x -= reach * (1.0 if since_strike < 0.14 else 1.0 - (since_strike - 0.14) / 0.26)
		elif st == "move" and now >= foe.t0 and MOVES[foe.move].get("kind", "") == "wait":
			# 等：转过身望着河，攥紧缆绳
			frame = 7
			face = 1.0
			pos.x += 10.0
			tilt = sin(now * 1.4) * 0.025
		elif st == "move" and now >= foe.t0 and MOVES[foe.move].get("kind", "") == "shield":
			frame = 4
			squash = 0.96
			pos.x += 10.0
		elif st == "move" and now >= foe.t0:
			var m: Dictionary = MOVES[foe.move]
			var next_i: int = foe.done.find(false)
			if next_i >= 0:
				var hit_t: float = foe.impacts[next_i]
				var from: float = maxf(float(foe.t0), last_hit + 0.4)
				var near := clampf((now - from) / maxf(hit_t - from, 0.01), 0.0, 1.0)
				if m.get("charge", false):
					# 蓄：蹲下去，越蓄越抖
					frame = 7
					squash = 1.0 - 0.1 * _ease(near)
					pos.x += sin(now * 70.0) * 3.0 * near
					tint = tint.lerp(Color(1.3, 1.05, 0.6), near * 0.5)
				else:
					frame = 4
					var feint_t: float = foe.t0 + float(m.get("feint", -99.0)) * beat
					if m.has("feint") and absf(now - feint_t) < 0.16:
						# 假扑：往前一探，又缩回去
						frame = 5
						pos.x -= 40.0 * (1.0 - absf(now - feint_t) / 0.16)
					else:
						pos.x += 16.0 * near + sin(now * 60.0) * 2.5 * near * near
					if m.heavy:
						tint = tint.lerp(Color(1.4, 0.55, 0.4), near * 0.7)
		elif st == "open":
			# 破绽：往后仰着，晃
			frame = 6
			tilt = -0.14 + sin(now * 5.0) * 0.05
			pos.x += 24.0
		elif st == "recover":
			frame = 6
		var since_hit: float = now - float(foe.hit_t)
		if since_hit < 0.22:
			pos.x += 14.0 * (1.0 - since_hit / 0.22)
			tilt += 0.06 * (1.0 - since_hit / 0.22)
		var since_parry: float = now - float(foe.parried_t)
		if since_parry < 0.35:
			pos.x += 34.0 * (1.0 - since_parry / 0.35)
			frame = 6
	var light := _light()
	if boss.get("rope", false):
		_draw_rope(c, pos, st, light)
	c.draw_set_transform(pos, tilt, Vector2(face * px, px * squash))
	var cell := CELL * TEXEL
	var region := Rect2(Vector2(frame % 4, frame / 4) * cell, cell)
	c.draw_texture_rect_region(_atlas, Rect2(-PIVOT, CELL), region, Color(tint.r * light, tint.g * light, tint.b * light, alpha))
	c.draw_set_transform(Vector2.ZERO)


## 藤祟手里那根缆绳，一头拴在台右边看不见的渡船上。等人的时候绷紧；解缆之后落在地上
func _draw_rope(c: Node2D, body: Vector2, st: String, light: float) -> void:
	var col := Color(0.2 * light, 0.1 * light, 0.05 * light, 0.9)
	var boat := Vector2(stage.end.x + 30.0, floor_y - 34.0)
	if st == "dead":
		var a := clampf(1.0 - (now - float(foe.dead_at) - 1.2) / 0.8, 0.0, 1.0)
		var drop := clampf((now - float(foe.dead_at)) / 0.5, 0.0, 1.0)
		var pts := PackedVector2Array()
		for k in 17:
			var u := k / 16.0
			var x := lerpf(body.x - 10.0, boat.x, u)
			var y := lerpf(lerpf(body.y - boss.height * 0.45, floor_y - 2.0, drop), boat.y + 30.0 * drop, u)
			pts.append(Vector2(x, y + sin(u * 9.0) * 3.0 * drop))
		c.draw_polyline(pts, Color(col.r, col.g, col.b, col.a * a), 3.0)
		return
	var waiting: bool = st == "move" and now >= foe.t0 and MOVES[foe.move].get("kind", "") == "wait"
	var hand := body + Vector2(18.0 if waiting else 28.0, -boss.height * 0.47)
	var sag := 4.0 if waiting else 26.0 + sin(now * 1.7) * 4.0
	var pts := PackedVector2Array()
	for k in 17:
		var u := k / 16.0
		pts.append(hand.lerp(boat, u) + Vector2(0, sag * 4.0 * u * (1.0 - u)))
	c.draw_polyline(pts, col, 4.0)


func _draw_fx(c: Node2D) -> void:
	_draw_vines(c)
	for p in papers:
		var a := clampf(1.0 - (now - p.t0) / p.life, 0.0, 1.0)
		c.draw_set_transform(p.pos, p.rot, Vector2(1.0, absf(sin(p.rot * 1.7)) * 0.7 + 0.3))
		var col := Color(1.0, 0.8, 0.35, a) if p.spin > 0.0 else Color(1.0, 0.35, 0.75, a)
		c.draw_colored_polygon(PackedVector2Array([Vector2(-6, -8), Vector2(5, -5), Vector2(4, 8), Vector2(-4, 5)]), col)
		c.draw_circle(Vector2.ZERO, 9.0, Color(col.r, col.g, col.b, a * 0.18))
		c.draw_set_transform(Vector2.ZERO)
	for f in fx:
		var life: float = f.get("life", 0.7)
		var u: float = (now - f.t0) / life
		match f.kind:
			"hit":
				var k := clampi(int((now - f.t0) * 30.0), 0, 9)
				var cell := Vector2(113, 79) * 2.0
				var px := 1.6
				c.draw_texture_rect_region(_hit_tex, Rect2(f.pos - Vector2(35, 64) * px, Vector2(113, 79) * px),
					Rect2(Vector2(k * cell.x, 0), cell), Color(1.1, 1.0, 0.9))
			"slash":
				var a := clampf(1.0 - u * 1.6, 0.0, 1.0)
				var size := Vector2(300, 202) * (1.0 + u * 0.4)
				c.draw_set_transform(f.pos, -0.3 + u * 0.5, Vector2.ONE)
				c.draw_texture_rect(_slash_tex, Rect2(-size * 0.5, size), false, Color(1.0, 0.7, 0.95, a))
				c.draw_set_transform(Vector2.ZERO)
			"thrust":
				# 刺：一道直的亮线戳过去
				var a := clampf(1.0 - u * 2.2, 0.0, 1.0)
				var from: Vector2 = f.pos + Vector2(-110.0 + u * 40.0, 10.0)
				c.draw_line(from, f.pos + Vector2(20.0 + u * 30.0, 0.0), Color(1.0, 0.95, 0.75, a), 4.0 * (1.0 - u) + 1.0)
				c.draw_circle(f.pos + Vector2(20.0, 0.0), 10.0 * (1.0 - u), Color(1.0, 0.97, 0.85, a))
			"spark":
				var a := clampf(1.0 - u * 2.5, 0.0, 1.0)
				for k in 10:
					var ang := k * TAU / 10.0 + 0.3
					var r0 := 8.0 + u * 60.0
					var r1 := r0 + 22.0 * (1.0 - u)
					c.draw_line(f.pos + Vector2(cos(ang), sin(ang)) * r0, f.pos + Vector2(cos(ang), sin(ang)) * r1,
						Color(1.0, 0.92, 0.6, a), 3.0)
				c.draw_circle(f.pos, 14.0 * (1.0 - u), Color(1.0, 0.97, 0.85, a))
			"whip":
				# 抽：一道藤鞭从它手里甩到主角身前
				if now < f.t0:
					continue
				var a := clampf(1.0 - u, 0.0, 1.0)
				var from := Vector2(foe_x - 70.0, floor_y - boss.height * 0.62)
				var to := Vector2(hero_x + (70.0 if f.parried else 20.0), floor_y - HERO_HEIGHT * 0.62)
				var ctrl := (from + to) * 0.5 + Vector2(0, -90.0 * (1.0 - u))
				var pts := PackedVector2Array()
				for k in 13:
					var v := k / 12.0
					pts.append(from.lerp(ctrl, v).lerp(ctrl.lerp(to, v), v))
				c.draw_polyline(pts, Color(0.18, 0.1, 0.04, a), 5.0 * a + 1.0)
			"quake":
				# 震地：一道土浪沿台面推过去
				var a := clampf(1.0 - u, 0.0, 1.0)
				var x: float = f.pos.x - u * (foe_x - stage.position.x + 40.0)
				for k in 5:
					var xx := x + k * 18.0
					c.draw_colored_polygon(PackedVector2Array([Vector2(xx - 14, floor_y), Vector2(xx, floor_y - 26.0 * a * (1.0 - k * 0.15)),
						Vector2(xx + 14, floor_y)]), Color(0.35, 0.16, 0.06, a * 0.8))


## 藤祟的几样藤：贴地爬过来的「缠」、斩断的残藤、缠在脚上的藤圈、身前的藤盾
func _draw_vines(c: Node2D) -> void:
	if state == "title" or foe.is_empty() or foe.move == "":
		return
	var m: Dictionary = MOVES[foe.move]
	var ink := Color(0.17, 0.09, 0.03)
	var kind: String = m.get("kind", "")
	if kind == "ground" and foe.state in ["move", "recover", "open"] and now >= foe.t0:
		var hit_t: float = foe.impacts[0]
		var start := foe_x - 40.0
		var reach_x := hero_x + 16.0
		var tip := 0.0
		var a := 1.0
		if now < hit_t:
			tip = _ease(clampf((now - foe.t0) / (hit_t - foe.t0), 0.0, 1.0))
		elif now - float(foe.cut_t) < 0.7:
			# 斩断：前半截弹起来散掉，后半截缩回去
			var u := (now - float(foe.cut_t)) / 0.7
			for k in 3:
				var p := Vector2(reach_x + 40.0 + k * 26.0, floor_y - 6.0 - 60.0 * u * (1.0 - u) * (1.0 + k * 0.4))
				c.draw_set_transform(p, u * (3.0 + k), Vector2.ONE)
				c.draw_line(Vector2(-12, 0), Vector2(12, 0), Color(ink.r, ink.g, ink.b, 1.0 - u), 5.0)
				c.draw_set_transform(Vector2.ZERO)
			tip = 0.55 * (1.0 - u)
		else:
			var back := clampf((now - hit_t) / 0.5, 0.0, 1.0)
			tip = 1.0 - back
		if tip > 0.0:
			var end_x := lerpf(start, reach_x, tip)
			var pts := PackedVector2Array()
			var n := 24
			for k in n + 1:
				var v := k / float(n)
				var x := lerpf(start, end_x, v)
				var lift := 0.0
				if v > 0.85 and now < hit_t:
					lift = (v - 0.85) / 0.15 * 22.0 * tip  # 藤梢翘起来，像蛇抬头
				pts.append(Vector2(x, floor_y - 12.0 - lift + sin(v * 14.0 - now * 9.0) * 5.0))
			# 先描一圈亮边，好从芦苇里认出来
			c.draw_polyline(pts, Color(1.0, 0.85, 0.55, 0.55 * a), 14.0)
			c.draw_polyline(pts, Color(ink.r, ink.g, ink.b, a), 9.0)
			for k in range(3, n, 3):
				var side := -1.0 if k % 2 == 0 else 1.0
				c.draw_circle(pts[k] + Vector2(0, 8.0 * side), 5.0, Color(0.3, 0.4, 0.12, a))
	if now - float(foe.get("bound_t", -9.0)) < 0.8:
		# 被缠住：藤在脚上绕了几圈
		var u := (now - float(foe.bound_t)) / 0.8
		var at := Vector2(hero_x, floor_y) + _hero_offset()
		for k in 3:
			var y := at.y - 14.0 - k * 22.0
			c.draw_arc(Vector2(at.x, y), 24.0 - k * 2.0, 0.2, PI + 0.6, 14, Color(ink.r, ink.g, ink.b, 1.0 - u), 5.0)
	if kind == "shield" and foe.state == "move" and now >= foe.t0:
		var appear := clampf((now - foe.t0) / 0.3, 0.0, 1.0)
		var center := Vector2(foe_x - 62.0, floor_y - boss.height * 0.5)
		var r := 58.0 * appear
		for k in 6:
			var a0 := k * TAU / 6.0 + now * 0.4
			c.draw_arc(center + Vector2(cos(a0), sin(a0)) * 10.0, r, a0, a0 + 2.2, 18, ink, 6.0)
		for k in 8:
			var a0 := k * TAU / 8.0
			c.draw_circle(center + Vector2(cos(a0), sin(a0)) * r * 0.9, 5.0, Color(0.25, 0.32, 0.1, 0.95))
		if int(foe.pierces) >= 1:
			c.draw_line(center + Vector2(-20, -24), center + Vector2(8, 4), Color(1.0, 0.85, 0.5, 0.8), 3.0)
			c.draw_line(center + Vector2(8, 4), center + Vector2(-6, 26), Color(1.0, 0.85, 0.5, 0.8), 3.0)


# ================================================================ 画：台口、按钮、提示

func _draw_front(c: Node2D) -> void:
	_draw_valance(c)
	_draw_top(c)
	_draw_tell(c)
	_draw_buttons(c)
	if now < mantang_until:
		_text(c, HEAD, "气势满", Vector2(stage.position.x + 52.0, stage.position.y + 70.0), 22, Color(1.0, 0.8, 0.4, 0.9), true)
	if combo >= 3 and state == "fight":
		_text(c, HEAD, "%d" % combo, Vector2(stage.position.x + 40.0, stage.position.y + 112.0), 30, GOLD * Color(1, 1, 1, 0.85), true)
		_text(c, FONT, "连对", Vector2(stage.position.x + 40.0, stage.position.y + 132.0), 13, GOLD * Color(1, 1, 1, 0.75), true)
	for p in popups:
		var u: float = (now - p.t0) / p.life
		var col: Color = p.color
		col.a *= clampf(1.0 - u * u, 0.0, 1.0)
		_text(c, HEAD, p.text, p.pos + Vector2(0, -26.0 * u), p.size, col, true)
	_draw_banner(c)
	_draw_overlay(c)


func _draw_valance(c: Node2D) -> void:
	var top := stage.position.y - 14.0
	for k in max_lamps:
		var x := stage.get_center().x + (k - (max_lamps - 1) * 0.5) * 34.0
		var y := top + 52.0
		c.draw_line(Vector2(x, top + 14), Vector2(x, y - 6), Color(0.55, 0.35, 0.2), 1.5)
		c.draw_colored_polygon(PackedVector2Array([Vector2(x - 9, y - 6), Vector2(x + 9, y - 6), Vector2(x + 5, y + 2), Vector2(x - 5, y + 2)]),
			Color(0.6, 0.12, 0.06))
		if k < lamps:
			var flick := 1.0 + 0.15 * sin(now * 17.0 + k * 2.1)
			c.draw_circle(Vector2(x, y - 12), 11.0 * flick, Color(1.0, 0.7, 0.25, 0.18))
			c.draw_colored_polygon(PackedVector2Array([Vector2(x - 3.5, y - 7), Vector2(x + 3.5, y - 7), Vector2(x, y - 7 - 12.0 * flick)]),
				Color(1.0, 0.82, 0.4))
		else:
			c.draw_circle(Vector2(x, y - 14 - fmod(now * 6.0 + k * 3.0, 8.0)), 2.0, Color(0.5, 0.45, 0.4, 0.35))


func _draw_audience(c: Node2D, light: float) -> void:
	var base := stage.end.y + 12.0
	var rows := [[base + 40.0, 14.0, 9], [base + 74.0, 17.0, 7]]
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
			c.draw_rect(Rect2(x - rad * 1.7, y + rad * 0.6 - jump, rad * 3.4, 30.0), Color(0.05, 0.03, 0.02))
		r += 1


func _draw_top(c: Node2D) -> void:
	_text(c, HEAD, title, Vector2(W * 0.5, 34.0), 22, Color(0.95, 0.84, 0.62), true)
	if state == "title":
		return
	_text(c, FONT, "%s%s" % [boss.name, "  · 急" if rage else ""], Vector2(22.0, 64.0), 15, Color(0.85, 0.72, 0.55), false)
	var bar := Rect2(22.0, 73.0, W - 44.0, 9.0)
	c.draw_rect(bar.grow(3.0), Color(0.05, 0.02, 0.02, 0.9))
	c.draw_rect(bar.grow(3.0), Color(0.85, 0.62, 0.3, 0.8), false, 1.5)
	c.draw_rect(bar, Color(0.2, 0.04, 0.03))
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(foe.hp) / float(boss.hp), bar.size.y)), Color(0.85, 0.1, 0.06))
	c.draw_line(Vector2(bar.position.x + bar.size.x * 0.5, bar.position.y - 2), Vector2(bar.position.x + bar.size.x * 0.5, bar.end.y + 2),
		Color(0.95, 0.8, 0.5, 0.7), 1.5)
	# 叫好
	var cb := Rect2(W - 130.0, 56.0, 108.0, 6.0)
	_text(c, FONT, "气势", Vector2(cb.position.x - 34.0, 64.0), 12, Color(0.9, 0.76, 0.5), false)
	c.draw_rect(cb, Color(0.16, 0.08, 0.05))
	c.draw_rect(Rect2(cb.position, Vector2(cb.size.x * cheer / 100.0, cb.size.y)), Color(1.0, 0.72, 0.3))


## 妖头顶亮一个字：扑 / 危 / 蓄 / 隙。字只说它在干什么，该按哪个要自己判断
func _draw_tell(c: Node2D) -> void:
	if state != "fight":
		return
	var ch := ""
	var col := Color.WHITE
	var fill := 1.0
	var grow := _foe_grow()
	var at := Vector2(foe_x - 6.0, floor_y - boss.height * grow - 22.0)
	var charge := false
	if foe.state == "move" and now >= foe.t0:
		var m: Dictionary = MOVES[foe.move]
		ch = m.tell
		charge = m.get("charge", false)
		if m.has("length"):
			fill = clampf((now - foe.t0) / (float(m.length) * beat), 0.0, 1.0)
		else:
			var next_i: int = foe.done.find(false)
			if next_i < 0:
				return
			var hit_t: float = foe.impacts[next_i]
			fill = clampf((now - foe.t0) / maxf(hit_t - foe.t0, 0.01), 0.0, 1.0)
		match m.get("kind", ""):
			"ground":
				col = SKY
			"shield":
				col = GOLD
			"wait":
				col = STILL
			_:
				col = VERMILION if m.heavy and not charge else (GOLD if charge else Color(0.95, 0.9, 0.8))
	elif foe.state == "open":
		ch = "隙"
		col = JADE
		fill = clampf((foe.until - now) / (2.0 * beat), 0.0, 1.0)
	else:
		return
	var r := 19.0
	var pulse := 1.0 + 0.08 * sin(now * 14.0)
	c.draw_circle(at, (r + 6.0) * pulse, Color(col.r, col.g, col.b, 0.18))
	c.draw_circle(at, r, Color(0.12, 0.05, 0.02, 0.9))
	if charge:
		# 金圈从外往里收：收拢就要震地了
		c.draw_arc(at, r + 4.0 + 40.0 * (1.0 - fill), 0, TAU, 40, Color(GOLD.r, GOLD.g, GOLD.b, 0.4 + 0.5 * fill), 3.0)
	c.draw_arc(at, r, -PI * 0.5, -PI * 0.5 + TAU * fill, 32, col, 3.0)
	_text(c, HEAD, ch, at + Vector2(0, 7.5), 21, col, true)


func _draw_buttons(c: Node2D) -> void:
	if hint != "" and now < hint_until and state == "fight":
		var a := clampf((hint_until - now) / 0.5, 0.0, 1.0)
		var y: float = buttons.guard.position.y - 22.0
		draw_multiline_hint(c, hint, y, a)
	for k in ORDER.size():
		var id: String = ORDER[k]
		var r: Rect2 = buttons[id]
		var since: float = now - float(_press_t.get(id, -9.0))
		var down := since < 0.12
		var shake := 0.0
		var denied: float = now - float(_denied_t.get(id, -9.0))
		if denied < 0.2:
			shake = sin(denied * 80.0) * 4.0 * (1.0 - denied / 0.2)
		var box := r
		box.position.x += shake
		if down:
			box = box.grow(-3.0)
		# 暗漆描金的按钮，金字；按下去亮一下
		var paper := box.grow(4.0)
		var lit := 1.25 if down else 1.0
		if button_tex != null:
			c.draw_texture_rect(button_tex, paper, false, Color(lit, lit, lit))
		else:
			c.draw_rect(box, Color(0.2, 0.06, 0.05) * lit)
		var glyph_col := Color(1.0, 0.86, 0.5)
		_text(c, HEAD, ACTIONS[id].name, box.get_center() + Vector2(0, 8), 40, glyph_col, true)
		_text(c, FONT, ACTIONS[id].sub, Vector2(box.get_center().x, box.end.y - 13.0), 12, Color(0.9, 0.78, 0.6, 0.85), true)
		# 收势中：按钮压暗，从上往下退
		if state == "fight" and now < busy_until:
			var total: float = ACTIONS[act].busy if act != "" else 0.35
			var u := clampf((busy_until - now) / total, 0.0, 1.0)
			c.draw_rect(Rect2(box.position, Vector2(box.size.x, box.size.y * u)), Color(0, 0, 0, 0.45))
	_text(c, FONT, "防", Vector2((buttons.guard.position.x + buttons.dodge.end.x) * 0.5, buttons.guard.end.y + 22.0), 12,
		Color(0.7, 0.6, 0.48), true)
	_text(c, FONT, "攻", Vector2((buttons.slash.position.x + buttons.thrust.end.x) * 0.5, buttons.guard.end.y + 22.0), 12,
		Color(0.7, 0.6, 0.48), true)


func draw_multiline_hint(c: Node2D, s: String, y: float, a: float) -> void:
	var size := 15
	var w := FONT.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if w <= W - 30.0:
		_text(c, FONT, s, Vector2(W * 0.5, y), size, Color(1.0, 0.93, 0.78, a), true)
		return
	# 太长就从破折号处断成两行
	var parts := s.split(" —— ")
	if parts.size() == 2:
		_text(c, FONT, parts[0], Vector2(W * 0.5, y - 20.0), size, Color(1.0, 0.93, 0.78, a), true)
		_text(c, HEAD, parts[1], Vector2(W * 0.5, y), size + 1, Color(1.0, 0.85, 0.5, a), true)
	else:
		_text(c, FONT, s, Vector2(W * 0.5, y), 13, Color(1.0, 0.93, 0.78, a), true)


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
		c.draw_rect(Rect2(0, 0, W, H), Color(0.05, 0.02, 0.01, 0.78 * a))
		var grade: String = result.get("grade", _grade())
		var cy := H * 0.28
		_text(c, HEAD, "香尽收场" if timed_out else "收锣", Vector2(W * 0.5, cy - 70), 22, Color(0.9, 0.75, 0.5, a), true)
		_text(c, HEAD, grade, Vector2(W * 0.5, cy), 46, Color(1.0, 0.8, 0.4, a), true)
		var used := minf(now - fight_t, INCENSE) if not timed_out else INCENSE
		var did := []
		for pair in [["挡", "parry"], ["闪", "dodge"], ["打断", "break"], ["斩藤", "cut"], ["扎盾", "pierce"], ["陪等", "wait"], ["砍破绽", "chop"]]:
			if tally[pair[1]] > 0 or pair[1] in ["parry", "dodge", "chop"]:
				did.append("%s %d" % [pair[0], tally[pair[1]]])
		var lines := ["   ".join(did.slice(0, 4))]
		if did.size() > 4:
			lines.append("   ".join(did.slice(4)))
		lines += ["挨打 %d   被架住 %d   最长连对 %d" % [tally.hurt, tally.bounce, best_combo],
			"剩灯 %d / %d   用时 %d 秒" % [lamps, max_lamps, int(used)]]
		for k in lines.size():
			_text(c, FONT, lines[k], Vector2(W * 0.5, cy + 54 + k * 28), 16, Color(0.95, 0.88, 0.75, a), true)
		var y := cy + 66.0 + lines.size() * 28.0
		var drops: Dictionary = result.get("drops", {})
		if not drops.is_empty():
			_text(c, HEAD, "村里谢戏", Vector2(W * 0.5, y), 18, Color(0.9, 0.75, 0.5, a), true)
			var keys := drops.keys()
			for k in keys.size():
				var x := W * 0.5 + (k - (keys.size() - 1) * 0.5) * 84.0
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
			var tip := "点一下 回路线图" if village != "" else "点一下 再打一场"
			_text(c, FONT, tip, Vector2(W * 0.5, buttons.guard.position.y - 30.0), 16, Color(0.9, 0.75, 0.5, a * (0.6 + 0.4 * sin(now * 4.0))), true)
	elif state == "fail":
		var a := clampf((now - _dim_t - 0.8) / 0.8, 0.0, 1.0)
		c.draw_rect(Rect2(0, 0, W, H), Color(0.02, 0.01, 0.0, 0.6 * a))
		_text(c, HEAD, "灯灭了", Vector2(W * 0.5, H * 0.38), 42, Color(0.85, 0.7, 0.5, a), true)
		var tip := "这折演砸了 · 点一下回路线图" if village != "" else "这折演砸了 · 点一下重打"
		_text(c, FONT, tip, Vector2(W * 0.5, H * 0.38 + 44), 17, Color(0.85, 0.7, 0.5, a), true)


func _text(c: Node2D, font: Font, s: String, pos: Vector2, size: int, col: Color, centered: bool) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	c.draw_string(font, pos - Vector2(w * 0.5 if centered else 0.0, 0.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
