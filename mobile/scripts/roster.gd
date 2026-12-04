extends RefCounted
## 角色表：五只妖精打底，一路打服的守关神仙收进队伍（设定见 docs/yaojing-story.md「队伍与战斗」）。
## 每个角色有一个五行属性，属性定她唯一的动作：金挡、水闪、木破、火攻、土随机。
## 最多四人上阵；四个按钮一个对一个上阵角色。
## 青蛇（碧绡）和蜘蛛（夜络）有自己从 PSD 切的整套皮影（prototype/cutout/body_qingshe、body_zhizhu），
## 其余还共用女角色底身 body_f_v3；神仙还没有皮影，暂时也借这具底身，按属性染色区分。

const Pigments = preload("res://scripts/pigments.gd")
# 五行字色与边色，取自 pigments.gd 的敦煌矿物色。
const ELEMENT_TINTS = Pigments.INK
const ELEMENT_GLOW = Pigments.GLOW

## 属性 → 动作
const ACTIONS := {"jin": &"block", "shui": &"dodge", "mu": &"break", "huo": &"strike", "tu": &"random"}
const ACTION_NAMES := {&"block": "挡", &"dodge": "闪", &"break": "破", &"strike": "攻", &"random": "随机"}
const PARTY_SIZE := 4

## 五只妖精：存档里记 id，界面上显示名字。顺序就是建角色时的排列
const YAOJING := {
	"qingshe": {"name": "青蛇精", "note": "闪开反咬一口毒，冷而记仇", "element": "shui"},
	"huohu": {"name": "火狐精", "note": "狐火连打，嘴硬心软", "element": "huo"},
	"zhizhu": {"name": "蜘蛛精", "note": "出什么招看心情，最会算计", "element": "tu"},
	"liyu": {"name": "鲤鱼精", "note": "挡完顺势撞回去，一心跳龙门", "element": "jin"},
	"huayao": {"name": "花妖", "note": "藤蔓破开护体，顺带回点血", "element": "mu"}
}
## 守关神仙：打赢 layer 那一层就收进队伍。天门守门天王打赢即封神，不入队，不在表里。
const GODS := {
	"tudi": {"name": "土地公", "note": "拄拐的老土地，出招随缘", "element": "tu", "layer": 5},
	"shanshen": {"name": "山神", "note": "一棍敲碎护体", "element": "mu", "layer": 10},
	"hebo": {"name": "河伯", "note": "随水一让就躲开", "element": "shui", "layer": 15},
	"longwang": {"name": "龙王", "note": "翻浪闪身，鲤鱼精的对头", "element": "shui", "layer": 20},
	"chenghuang": {"name": "城隍", "note": "判官笔下没准数", "element": "tu", "layer": 23},
	"menshen": {"name": "门神", "note": "两扇门板硬挡", "element": "jin", "layer": 27},
	"zhongkui": {"name": "钟馗", "note": "专门捉妖，剑下最狠", "element": "huo", "layer": 30},
	"leigong": {"name": "雷公", "note": "一锤震碎护体", "element": "mu", "layer": 35},
	"dianmu": {"name": "电母", "note": "镜光一闪就打", "element": "huo", "layer": 40}
}
## 同一个动作，各人顺带的小效果不一样（party_battle.gd 结算）：
##   counter 挡/闪化解后还手的倍率；heal 破开后回队伍生命的比例；power 出手伤害倍率；cooldown 冷却倍率
const TRAITS := {
	"liyu": {"counter": 1.0},
	"qingshe": {"counter": 0.8, "poison": true},
	"huayao": {"heal": 0.05},
	"huohu": {"cooldown": 0.85},
	"zhizhu": {"power": 0.9},
	"tudi": {"power": 0.85, "heal": 0.03},
	"shanshen": {"power": 1.15},
	"hebo": {"counter": 0.5, "cooldown": 0.85},
	"longwang": {"counter": 1.2},
	"chenghuang": {"power": 1.05},
	"menshen": {"counter": 0.7, "cooldown": 0.8},
	"zhongkui": {"power": 1.3, "cooldown": 1.1},
	"leigong": {"power": 1.3},
	"dianmu": {"power": 1.1, "cooldown": 0.8}
}
const DEFAULT := "qingshe"
## 还没有自己那套皮影的角色用的共用底身（prototype/cutout 下的目录）
const BODY := "body_f_v3"
## 有自己那套皮影的角色
const BODIES := {"qingshe": "body_qingshe", "zhizhu": "body_zhizhu"}
## 默认编队按这个属性顺序补人：先有攻，再有挡、闪、破，最后土
const FILL_ORDER := ["huo", "jin", "shui", "mu", "tu"]


static func ids() -> Array:
	return YAOJING.keys()


static func god_ids() -> Array:
	return GODS.keys()


static func all_ids() -> Array:
	return YAOJING.keys() + GODS.keys()


static func has(id: String) -> bool:
	return YAOJING.has(id) or GODS.has(id)


static func is_god(id: String) -> bool:
	return GODS.has(id)


static func entry(id: String) -> Dictionary:
	if YAOJING.has(id):
		return YAOJING[id]
	return GODS.get(id, YAOJING[DEFAULT])


## 存档里领头的妖精 id；没有或不认识（比如旧存档记的是女神）就当青蛇精
static func of(person: Dictionary) -> String:
	var id := String(person.get("yaojing", ""))
	return id if YAOJING.has(id) else DEFAULT


## 这个角色的皮影目录
static func body_of(id: String) -> String:
	return BODIES.get(id, BODY)


static func name_of(id: String) -> String:
	return entry(id).name


static func element_of(id: String) -> String:
	return entry(id).element


static func action_of(id: String) -> StringName:
	return ACTIONS[element_of(id)]


static func traits_of(id: String) -> Dictionary:
	return TRAITS.get(id, {})


## 打赢这一层收进队伍的神仙；这一层没有就是空串
static func god_for_layer(layer: int) -> String:
	for id in GODS:
		if int(GODS[id].layer) == layer:
			return id
	return ""


## 新角色手上的人：五只妖精都在
static func starting_owned() -> Array:
	return YAOJING.keys()


## 默认编队：领头的妖精站第一位，其余按 FILL_ORDER 的属性顺序从手上的人里补满四人
static func default_party(leader: String, owned: Array) -> Array:
	var party: Array = [leader] if owned.has(leader) else []
	for element in FILL_ORDER:
		for id in owned:
			if party.size() >= PARTY_SIZE:
				return party
			if not party.has(id) and element_of(id) == element:
				party.append(id)
	return party


## 把存档里的编队洗干净：只留手上有的、不重复的，最多四人；一个都没有就按默认补
static func clean_party(party: Variant, owned: Array, leader: String) -> Array:
	var clean: Array = []
	if party is Array:
		for id in party:
			var key := String(id)
			if owned.has(key) and not clean.has(key) and clean.size() < PARTY_SIZE:
				clean.append(key)
	return clean if not clean.is_empty() else default_party(leader, owned)
