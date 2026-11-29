extends RefCounted
## 巡演：戏班沿一张分岔的路线图走村串乡，每个村子闹一种妖，演一折驱妖戏。
## 走哪条路就遇哪些妖，掉哪些碎片；碎片攒齐了收进「图谱」，换成实打实的好处。
##
## 存档在 user://tour.json。路线图和一折战斗两个场景之间用这里的静态变量传话。

const SAVE := "user://tour.json"

## 妖：一折里的一场。P = 你打的小节，M = 它打的小节；数字是拍子（一小节四拍）
const MONSTERS := {
	"shanxiao": {"name": "山魈", "art": "shanxiao", "height": 182.0, "hp": 30, "bpm": 96.0, "qupai": "慢长锤",
		"cycle": ["P", "P", "M"], "P": [0.0, 1.0, 2.0], "M": [2.0], "frag": "shanxiao"},
	"vine": {"name": "藤祟", "art": "vine-spirit", "height": 176.0, "hp": 44, "bpm": 100.0, "qupai": "垛板",
		"cycle": ["P", "M", "P", "M2"], "P": [0.0, 1.0, 2.0], "M": [2.0], "M2": [1.0, 2.5], "frag": "vine"},
	"fox": {"name": "火狐", "art": "fire-fox", "height": 150.0, "hp": 60, "bpm": 106.0, "qupai": "快长锤",
		"cycle": ["P", "M", "P", "P", "M2"], "P": [0.0, 1.0, 1.5, 2.0], "M": [2.0], "M2": [1.5, 2.5], "frag": "fox"},
	"guardian": {"name": "岳卫", "art": "guardian", "height": 172.0, "hp": 130, "bpm": 116.0, "qupai": "急急风",
		"cycle": ["P", "M", "P", "M2"], "P": [0.0, 0.5, 1.0, 2.0], "M": [2.0], "M2": [1.0, 2.0, 2.5],
		"rage_bpm": 132.0, "frag": "guardian"},
}

## 碎片
const FRAGS := {
	"shanxiao": {"name": "山魈面", "color": Color(0.55, 0.33, 0.16)},
	"vine": {"name": "藤心", "color": Color(0.36, 0.55, 0.25)},
	"fox": {"name": "狐尾翎", "color": Color(0.9, 0.38, 0.14)},
	"guardian": {"name": "狮鬃", "color": Color(0.85, 0.62, 0.2)},
	"scale": {"name": "青鳞片", "color": Color(0.2, 0.6, 0.55)},
	"lotus": {"name": "金莲瓣", "color": Color(0.95, 0.78, 0.35)},
}

## 图谱：攒齐一样就收进来
const GOALS := [
	{"id": "shanxiao", "name": "山魈头茬", "need": {"shanxiao": 5}, "reward": "再遇山魈，伤害 +50%"},
	{"id": "vine", "name": "藤祟头茬", "need": {"vine": 5}, "reward": "再遇藤祟，伤害 +50%"},
	{"id": "fox", "name": "火狐头茬", "need": {"fox": 5}, "reward": "再遇火狐，伤害 +50%"},
	{"id": "guardian", "name": "岳卫头茬", "need": {"guardian": 3}, "reward": "再遇岳卫，伤害 +50%"},
	{"id": "qingshe", "name": "青蛇戏服", "need": {"scale": 6}, "reward": "换上青蛇戏服，多一盏灯"},
	{"id": "lotus", "name": "金莲灯台", "need": {"lotus": 4}, "reward": "叫好攒得快三成"},
]

## 挂机上供：演过的村子留一个徒弟驻场唱戏，乡亲按时往供桌上摆碎片。
## 演得越好，那村的戏越叫座，供得越快；供桌摆满就不再加，得回来收。
const OFFER_EVERY := {"满堂彩": 1200.0, "叫好连连": 1800.0, "台下稀落": 2700.0}  # 秒一片
const OFFER_CAP := 8
const GRADE_RANK := {"台下稀落": 0, "叫好连连": 1, "满堂彩": 2}

## 村子。layer 是第几站（0 是戏班出发处），next 是往上能走到的村子；duel 的村子进村打读招战（duel.tscn），其余还是锣鼓点一折
const VILLAGES := {
	"start": {"name": "戏班", "layer": 0, "x": 0.5, "next": ["liuxi", "gudu"]},
	"liuxi": {"name": "柳溪村", "title": "柳溪村 · 山魈偷柳", "layer": 1, "x": 0.28, "next": ["shiqiao", "fenglin"],
		"story": "柳溪村的柳树一夜秃了枝，夜里有人见山魈背着柳条进山。村长请戏班唱一折，把它引出来。",
		"foes": ["shanxiao"], "bonus": "lotus", "ground": "house", "hang": "willow", "duel": true},
	"gudu": {"name": "古渡口", "title": "古渡口 · 藤缠渡船", "layer": 1, "x": 0.72, "next": ["fenglin", "luhua"],
		"story": "渡船被水下的藤缠住，三天没过一个人。老辈人说，那藤是在等人，等最后一个人上了船才肯解缆。",
		"foes": ["vine"], "bonus": "scale", "ground": "reeds", "hang": "willow", "duel": true},
	"shiqiao": {"name": "石桥镇", "title": "石桥镇 · 火狐过桥", "layer": 2, "x": 0.2, "next": ["yuewang"],
		"story": "每到月半，桥上就有一串火光走过，第二天谁家的谷仓就烧了。",
		"foes": ["shanxiao", "fox"], "bonus": "lotus", "ground": "bridge", "hang": "willow"},
	"fenglin": {"name": "枫林寨", "title": "枫林寨 · 狐藤争山", "layer": 2, "x": 0.5, "next": ["yuewang"],
		"story": "寨后的枫林里，火狐和藤祟为一座山头打了半个月，寨子夹在中间。",
		"foes": ["vine", "fox"], "bonus": "scale", "ground": "pine", "hang": ""},
	"luhua": {"name": "芦花荡", "title": "芦花荡 · 青鳞夜游", "layer": 2, "x": 0.8, "next": ["yuewang"],
		"story": "芦苇荡里夜夜有青光游动，打渔的捞上来几片青鳞，比铜钱还硬。",
		"foes": ["vine", "vine"], "bonus": "scale", "ground": "reeds", "hang": ""},
	"yuewang": {"name": "岳王庙", "title": "岳王庙 · 石狮离座", "layer": 3, "x": 0.5, "next": [],
		"story": "庙门口的石狮子不见了一只。剩下那只，眼睛是红的。",
		"foes": ["fox", "guardian"], "bonus": "lotus", "ground": "pavilion", "hang": "", "boss": true},
}

static var data := {}
## 路线图点了哪个村子，一折就演哪个村子；空的就是单独试玩（石桥驱妖）
static var village := ""
## 刚演完的一折：{village, win, drops}，回到地图时弹给玩家看
static var last_result := {}
## 录帧：跨场景接着数帧号
static var cap_frame := 0
## 测试用：把钟往后拨（秒），看挂机攒了多少
static var skew := 0.0


static func load_data() -> Dictionary:
	if not data.is_empty():
		return data
	var parsed = null
	if FileAccess.file_exists(SAVE):
		parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	data = parsed if parsed is Dictionary else {}
	for k in ["frags", "seen", "goals", "patrons"]:
		if not data.get(k) is Dictionary:
			data[k] = {}
	if not data.get("cleared") is Array:
		data.cleared = []
	if not data.has("at"):
		data.at = "start"
	if not data.has("tour"):
		data.tour = 1
	return data


static func save() -> void:
	data.seen_at = now()
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, " "))


static func reset_all() -> void:
	data = {}
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	load_data()


## 现在能去哪几个村子
static func reachable() -> Array:
	var d := load_data()
	return VILLAGES[d.at].next


static func frag_count(id: String) -> int:
	return int(load_data().frags.get(id, 0))


static func has_goal(id: String) -> bool:
	return load_data().goals.has(id)


## 这个村子的一折：几场妖的完整参数（按巡演第几趟、第几站加难度，集齐头茬的加伤害）
static func acts_for(id: String) -> Array:
	var v: Dictionary = VILLAGES[id]
	var d := load_data()
	var harder := 1.0 + 0.12 * (int(v.layer) - 1) + 0.2 * (int(d.tour) - 1)
	var out: Array = []
	for m in v.foes:
		var a: Dictionary = MONSTERS[m].duplicate(true)
		a.id = m
		a.hp = int(round(float(a.hp) * harder))
		a.bpm = float(a.bpm) + 3.0 * (int(v.layer) - 1)
		if a.has("rage_bpm"):
			a.rage_bpm = float(a.rage_bpm) + 3.0 * (int(v.layer) - 1)
		a.bane = has_goal(m)  # 头茬收齐了：伤害 +50%
		out.append(a)
	return out


static func outfit() -> String:
	return "青蛇" if has_goal("qingshe") else "凤火"


static func max_lamps() -> int:
	return 6 if has_goal("qingshe") else 5


static func cheer_rate() -> float:
	return 1.3 if has_goal("lotus") else 1.0


## 演完一个村子：按评价掉碎片，记进存档，标记走到这里
static func finish(id: String, win: bool, grade: String, kills: Array) -> Dictionary:
	var d := load_data()
	var drops := {}
	if win:
		var extra: int = {"满堂彩": 2, "叫好连连": 1}.get(grade, 0)
		for m in kills:
			var f: String = MONSTERS[m].frag
			drops[f] = int(drops.get(f, 0)) + 1 + (1 if randf() < 0.5 else 0) + (1 if extra >= 2 else 0)
		var bonus: String = VILLAGES[id].bonus
		drops[bonus] = int(drops.get(bonus, 0)) + 1 + extra
		for f in drops:
			d.frags[f] = int(d.frags.get(f, 0)) + int(drops[f])
		if not id in d.cleared:
			d.cleared.append(id)
		d.at = id
		# 留个徒弟在这村驻场：头一回演从现在起算供品；再演得更好就供得更快
		var p = d.patrons.get(id)
		if not p is Dictionary:
			d.patrons[id] = {"t": now(), "grade": grade}
		elif int(GRADE_RANK.get(grade, 0)) > int(GRADE_RANK.get(p.grade, 0)):
			p.grade = grade
	var done := complete_goals()
	last_result = {"village": id, "win": win, "grade": grade, "drops": drops, "goals": done}
	save()
	return last_result


## 碎片够了的图谱自动收进来（碎片扣掉），返回这次新收的
static func complete_goals() -> Array:
	var d := load_data()
	var done: Array = []
	for g in GOALS:
		if d.goals.has(g.id):
			continue
		var ok := true
		for f in g.need:
			if int(d.frags.get(f, 0)) < int(g.need[f]):
				ok = false
		if ok:
			for f in g.need:
				d.frags[f] = int(d.frags[f]) - int(g.need[f])
			d.goals[g.id] = true
			done.append(g.id)
	return done


## 一趟巡演走到头：回戏班重新出发，难度加一档，碎片和图谱都留着
static func new_tour() -> void:
	var d := load_data()
	d.tour = int(d.tour) + 1
	d.cleared = []
	d.at = "start"
	save()


static func tour_done() -> bool:
	return VILLAGES[load_data().at].get("boss", false)


# ---------------------------------------------------------------- 挂机上供

static func now() -> float:
	return Time.get_unix_time_from_system() + skew


static func is_patron(id: String) -> bool:
	return load_data().patrons.has(id)


static func offer_every(id: String) -> float:
	return float(OFFER_EVERY.get(load_data().patrons[id].grade, 1800.0))


## 这村供桌上现在摆了几片
static func offer_ready(id: String) -> int:
	if not is_patron(id):
		return 0
	return mini(int(_elapsed(id) / offer_every(id)), OFFER_CAP)


## 驻场后过了多久；手机时间往回调过的话从现在重新算，不出负数
static func _elapsed(id: String) -> float:
	var p: Dictionary = load_data().patrons[id]
	if float(p.t) > now():
		p.t = now()
	return now() - float(p.t)


## 下一片还差多少（0..1）；摆满了是 1
static func offer_progress(id: String) -> float:
	if offer_ready(id) >= OFFER_CAP:
		return 1.0
	return fmod(_elapsed(id), offer_every(id)) / offer_every(id)


## 供品从这村能出的碎片里抽：一半是村里特产，一半是这村闹过的妖
static func offer_pool(id: String) -> Array:
	var v: Dictionary = VILLAGES[id]
	var pool: Array = [v.bonus, v.bonus]
	for m in v.foes:
		pool.append(MONSTERS[m].frag)
	return pool


## 收供：返回 {drops, goals}
static func collect(ids: Array) -> Dictionary:
	var d := load_data()
	var drops := {}
	for id in ids:
		var n := offer_ready(id)
		if n <= 0:
			continue
		var p: Dictionary = d.patrons[id]
		# 摆满了的从现在重新算；没满的留着零头，不白等
		p.t = now() if n >= OFFER_CAP else float(p.t) + n * offer_every(id)
		var pool := offer_pool(id)
		for k in n:
			var f: String = pool[randi() % pool.size()]
			drops[f] = int(drops.get(f, 0)) + 1
	for f in drops:
		d.frags[f] = int(d.frags.get(f, 0)) + int(drops[f])
	var done := complete_goals()
	save()
	return {"drops": drops, "goals": done}


static func offers_total() -> int:
	var n := 0
	for id in load_data().patrons:
		n += offer_ready(id)
	return n


## 离开了多久（秒）；上次存档之前没记过就是 0
static func away_seconds() -> float:
	var d := load_data()
	if not d.has("seen_at"):
		return 0.0
	return maxf(0.0, now() - float(d.seen_at))


static func goal(id: String) -> Dictionary:
	for g in GOALS:
		if g.id == id:
			return g
	return {}


static func capture(vp: Viewport, dir: String, every: int) -> void:
	if cap_frame % every == 0 and cap_frame > 2:
		RenderingServer.force_draw(false)
		vp.get_texture().get_image().save_png("%s/%06d.png" % [dir, cap_frame])
	cap_frame += 1


## 画一枚碎片：一块镂空的牛皮，底色按碎片种类，中间刻一个字
static func draw_frag(c: CanvasItem, id: String, at: Vector2, r: float, alpha := 1.0, font: Font = null) -> void:
	var col: Color = FRAGS[id].color
	var pts := PackedVector2Array()
	for k in 6:
		var ang := k * TAU / 6.0 + PI / 6.0
		var rr := r * (1.0 if k % 2 == 0 else 0.86)
		pts.append(at + Vector2(cos(ang), sin(ang)) * rr)
	c.draw_colored_polygon(pts, Color(col.r * 0.45, col.g * 0.4, col.b * 0.35, alpha))
	var inner := PackedVector2Array()
	for p in pts:
		inner.append(at + (p - at) * 0.82)
	c.draw_colored_polygon(inner, Color(col.r, col.g, col.b, alpha))
	# 镂空：一圈小孔加中心一朵
	for k in 6:
		var ang := k * TAU / 6.0
		c.draw_circle(at + Vector2(cos(ang), sin(ang)) * r * 0.5, r * 0.09, Color(0.12, 0.05, 0.02, alpha * 0.8))
	c.draw_circle(at, r * 0.22, Color(0.12, 0.05, 0.02, alpha * 0.8))
	c.draw_circle(at, r * 0.12, Color(col.r * 1.2, col.g * 1.2, col.b * 1.1, alpha))
	c.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.18, 0.07, 0.03, alpha), 1.5)
