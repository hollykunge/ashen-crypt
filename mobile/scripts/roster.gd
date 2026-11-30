extends RefCounted
## 可玩角色：五位传说女神，共用女角色底身 body_f_v3，靠脸、发型、头饰、衣装区分（还没画）。

const Pigments = preload("res://scripts/pigments.gd")
# 五行字色与边色，取自 pigments.gd 的敦煌矿物色。
const ELEMENT_TINTS = Pigments.INK
const ELEMENT_GLOW = Pigments.GLOW

## 存档里记 id，界面上显示名字。顺序就是建角色时的排列
const GODDESSES := {
	"xuannv": {"name": "九天玄女", "note": "传授兵法的战神"},
	"nuwa": {"name": "女娲", "note": "人首蛇身，补天造人"},
	"nvjiao": {"name": "涂山女娇", "note": "涂山九尾狐，大禹之妻"},
	"hexiangu": {"name": "何仙姑", "note": "八仙之中的女仙"},
	"change": {"name": "嫦娥", "note": "奔月，居广寒宫"}
}
const DEFAULT := "xuannv"
## 女神共用的底身（prototype/cutout 下的目录）
const BODY := "body_f_v3"


static func ids() -> Array:
	return GODDESSES.keys()


## 存档里的女神 id；没有或不认识（比如旧存档只记了性别）就当九天玄女
static func of(person: Dictionary) -> String:
	var id := String(person.get("goddess", ""))
	return id if GODDESSES.has(id) else DEFAULT


static func name_of(id: String) -> String:
	return GODDESSES.get(id, GODDESSES[DEFAULT]).name
