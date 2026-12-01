extends RefCounted
## 可玩角色：五只修成人形的妖精，一路打守关神仙上天封神（设定见 docs/yaojing-story.md）。
## 共用女角色底身 body_f_v3，靠脸、发型、头饰、衣装区分（还没画）。

const Pigments = preload("res://scripts/pigments.gd")
# 五行字色与边色，取自 pigments.gd 的敦煌矿物色。
const ELEMENT_TINTS = Pigments.INK
const ELEMENT_GLOW = Pigments.GLOW

## 存档里记 id，界面上显示名字。顺序就是建角色时的排列
const YAOJING := {
	"qingshe": {"name": "青蛇精", "note": "快刺带毒，冷而记仇"},
	"huohu": {"name": "火狐精", "note": "闪避反击，嘴硬心软"},
	"zhizhu": {"name": "蜘蛛精", "note": "吐丝缠敌，最会算计"},
	"liyu": {"name": "鲤鱼精", "note": "挡完冲撞，一心跳龙门"},
	"huayao": {"name": "花妖", "note": "远程花瓣，能回血"}
}
const DEFAULT := "qingshe"
## 妖精共用的底身（prototype/cutout 下的目录）
const BODY := "body_f_v3"


static func ids() -> Array:
	return YAOJING.keys()


## 存档里的妖精 id；没有或不认识（比如旧存档记的是女神）就当青蛇精
static func of(person: Dictionary) -> String:
	var id := String(person.get("yaojing", ""))
	return id if YAOJING.has(id) else DEFAULT


static func name_of(id: String) -> String:
	return YAOJING.get(id, YAOJING[DEFAULT]).name
