extends RefCounted
## 一个角色的存档：领头的妖精、层数、灵砂、收进队伍的角色和编队、挂机与离线收益、规矩与叙事记录。
## 锻造装备已经删掉（docs/yaojing-story.md「队伍与战斗」），成长靠收人、换人。

const WuXing = preload("res://scripts/rules/wuxing.gd")
const Realm = preload("res://scripts/rules/realm.gd")
const Places = preload("res://scripts/rules/places.gd")
const Roster = preload("res://scripts/roster.gd")

## 第一格沿用旧存档的文件名（那时候游戏以锻造为主），老玩家的角色原地留在第一格
const SAVE_PATH := "user://forge-profile.json"
const VERSION := Realm.SAVE_VERSION
## 一台机器最多三个角色，各占一份存档
const MAX_CHARACTERS := 3
const NAME_LIMIT := 8
## 离线挂机：离开超过一分钟才结算，最多算 12 小时，按挂机效率的五成发
const OFFLINE_MIN_SECONDS := 60
const OFFLINE_CAP_SECONDS := 12 * 3600
const OFFLINE_RATE := 0.5
## 还没量过挂机效率的角色按这个估
const DEFAULT_KILLS_PER_HOUR := 1500.0
## 挂机击杀掉灵砂：两成概率，每十层多一枚
const SILVER_DROP_CHANCE := 0.2
## 驻留行善的谢礼：按本层每只怪掉的灵砂算这么多份
const AID_SILVER := 20
## 挑战失败后要调息这么多秒
const CHALLENGE_COOLDOWN := 30.0

var save_path: String
var state := _empty_profile()
var storage_error := ""


func _init(path: String = SAVE_PATH) -> void:
	save_path = path


func load_profile() -> void:
	state = _empty_profile()
	storage_error = ""
	if not FileAccess.file_exists(save_path):
		return
	var raw := FileAccess.get_file_as_string(save_path)
	var parsed = JSON.parse_string(raw)
	if not parsed is Dictionary:
		storage_error = "存档读取失败"
		return
	var version: int = int(parsed.get("version", 0))
	if version == VERSION and parsed.get("character") is Dictionary:
		state = parsed
		if _repair(state.character):
			_commit(state)
		return
	if version not in [1, 2, 3, 4]:
		storage_error = "存档读取失败"
		return
	# 旧存档先原样备份一份再升级
	var backup := save_path + ".v%d.bak" % version
	if not FileAccess.file_exists(backup):
		var file := FileAccess.open(backup, FileAccess.WRITE)
		if file == null or not file.store_string(raw):
			storage_error = "旧存档备份失败"
			return
		file.close()
	var migrated := _empty_profile()
	# v4 有角色：留下层数、灵砂和叙事，装备、材料丢掉，五只妖精都给上
	if version == 4 and parsed.get("character") is Dictionary and not parsed.character.is_empty():
		migrated.character = parsed.character
		migrated.character.version = VERSION
		_repair(migrated.character)
		for key in ["last_seen", "farm_kph", "challenge_retry_at", "relief_layer", "harder_edict"]:
			if parsed.has(key):
				migrated[key] = parsed[key]
	_commit(migrated)


## 补齐收人、编队字段，洗掉不认识的角色。改了返回 true
static func _repair(person: Dictionary) -> bool:
	if person.is_empty():
		return false
	var changed := false
	var leader := Roster.of(person)
	if String(person.get("yaojing", "")) != leader:
		person.yaojing = leader
		changed = true
	var owned: Array = []
	var saved = person.get("owned")
	if saved is Array:
		for id in saved:
			if Roster.has(String(id)) and not owned.has(String(id)):
				owned.append(String(id))
	for id in Roster.starting_owned():
		if not owned.has(id):
			owned.append(id)
	if owned != person.get("owned"):
		person.owned = owned
		changed = true
	var party := Roster.clean_party(person.get("party"), owned, leader)
	if party != person.get("party"):
		person.party = party
		changed = true
	return changed


static func stem_name(id: String) -> String:
	var index := WuXing.STEMS.find(id)
	return WuXing.STEM_NAMES[index] if index >= 0 else ""


func has_character() -> bool:
	return not character().is_empty()


func character() -> Dictionary:
	return state.character


# ── 角色栏位 ────────────────────────────────────────────────────────

static func slot_path(index: int, base: String = SAVE_PATH) -> String:
	if index <= 0:
		return base
	return "%s-%d.%s" % [base.get_basename(), index + 1, base.get_extension()]


## 读出某一格的存档给选角页看；空格或读坏的格返回的档案没有角色
static func peek(index: int, base: String = SAVE_PATH) -> RefCounted:
	var profile = load("res://scripts/profile.gd").new(slot_path(index, base))
	profile.load_profile()
	return profile


static func delete_slot(index: int, base: String = SAVE_PATH) -> bool:
	var path := slot_path(index, base)
	var removed := true
	for file in [path, path + ".tmp"]:
		if FileAccess.file_exists(file):
			removed = DirAccess.remove_absolute(file) == OK and removed
	return removed


## 没起名号就叫领头妖精的名字
func display_name() -> String:
	var title := String(character().get("name", "")).strip_edges()
	return title if not title.is_empty() else Roster.name_of(leader())


static func clean_name(title: String) -> String:
	return title.replace("\n", "").replace("\r", "").replace("\t", "").strip_edges().left(NAME_LIMIT)


func create_character(draft: Dictionary) -> bool:
	if has_character():
		return false
	var person := Realm.new_profile(String(draft.get("yaojing", "")))
	if person.is_empty():
		return false
	var title := clean_name(String(draft.get("name", "")))
	if not title.is_empty():
		person.name = title
	var next := state.duplicate(true)
	next.character = person
	next.created_at = Time.get_unix_time_from_system()
	return _commit(next)


# ── 收人与编队 ──────────────────────────────────────────────────────

func leader() -> String:
	return Roster.of(character())


func owned() -> Array:
	return character().get("owned", Roster.starting_owned())


func party() -> Array:
	return Roster.clean_party(character().get("party"), owned(), leader())


## 换编队：只能用手上的人，至少一人、最多四人、不重复
func set_party(members: Array) -> bool:
	if not has_character() or members.is_empty() or members.size() > Roster.PARTY_SIZE:
		return false
	var seen := {}
	for id in members:
		if not owned().has(String(id)) or seen.has(String(id)):
			return false
		seen[String(id)] = true
	var next := state.duplicate(true)
	next.character.party = members.map(func(id): return String(id))
	return _commit(next)


## 收一个神仙进队伍；编队没满就顺手站上去
func recruit(id: String) -> bool:
	if not has_character() or not Roster.has(id) or owned().has(id):
		return false
	var next := state.duplicate(true)
	var person: Dictionary = next.character
	person.owned = owned() + [id]
	var members := party()
	if members.size() < Roster.PARTY_SIZE:
		members.append(id)
	person.party = members
	return _commit(next)


# ── 挂机与离线收益 ──────────────────────────────────────────────────

static func silver_per_kill(layer_number: int) -> int:
	return 1 + floori((maxi(1, layer_number) - 1) / 10.0)


static func roll_farm_silver(random: RandomNumberGenerator, layer_number: int) -> int:
	if random.randf() >= SILVER_DROP_CHANCE:
		return 0
	return silver_per_kill(layer_number)


func last_seen() -> float:
	return float(state.get("last_seen", 0.0))


func kills_per_hour() -> float:
	var measured := float(state.get("farm_kph", 0.0))
	return measured if measured > 0.0 else DEFAULT_KILLS_PER_HOUR


## 记下此刻还在挂机，顺手把攒着的灵砂和量到的挂机效率写进存档
func checkpoint(now: float, silver_gain: int = 0, measured_kph: float = 0.0) -> bool:
	if not has_character():
		return false
	var next := state.duplicate(true)
	next.last_seen = now
	if silver_gain > 0:
		next.character.silver = silver() + silver_gain
	if measured_kph > 0.0:
		next.farm_kph = measured_kph
	return _commit(next)


## 离开这段时间应得多少。只算不发，由 claim_offline 一并入账
func offline_report(now: float) -> Dictionary:
	var since := last_seen()
	if not has_character() or since <= 0.0:
		return {}
	var away := now - since
	if away < OFFLINE_MIN_SECONDS:
		return {}
	var counted := minf(away, OFFLINE_CAP_SECONDS)
	var kills := floori(kills_per_hour() * OFFLINE_RATE * counted / 3600.0)
	var coins := roundi(kills * SILVER_DROP_CHANCE * silver_per_kill(layer()))
	return {"away": away, "counted": counted, "kills": kills, "silver": coins}


func claim_offline(report: Dictionary, now: float) -> bool:
	if not has_character():
		return false
	var next := state.duplicate(true)
	next.last_seen = now
	if not report.is_empty():
		next.character.silver = silver() + int(report.silver)
	return _commit(next)


func silver() -> int:
	return int(character().get("silver", 0))


func gain_silver(quantity: int) -> bool:
	if not has_character() or quantity <= 0:
		return false
	var next := state.duplicate(true)
	next.character.silver = silver() + quantity
	return _commit(next)


# ── 层数、境界、地方 ────────────────────────────────────────────────

func layer() -> int:
	return maxi(1, int(character().get("layer", 1)))


func ling() -> String:
	return WuXing.ling_of(layer())


## 境界一律现算：层数推出的档位，加上规矩欠下的 realm_offset（≤ 0）
func realm_index() -> int:
	var earned := floori((layer() - 1) / 10.0)
	var offset := int(character().get("realm_offset", 0))
	return clampi(earned + offset, 0, Realm.REALMS.size())


func realm() -> Dictionary:
	var index := realm_index()
	return Realm.REALMS[index] if index < Realm.REALMS.size() else Realm.WAITING


## 已渡过的天劫数 —— 规矩按这个解锁
func realms_cleared() -> int:
	return realm_index()


func place() -> Dictionary:
	return Places.place_of(layer())


func layer_caption() -> String:
	return "第 %d 层 · %s · 地气 %s · %s" % [layer(), place().name, ling_caption(ling()), realm().name]


static func ling_caption(stem: String) -> String:
	return stem_name(stem) + String(WuXing.ELEMENT_NAMES.get(WuXing.stem_element(stem), ""))


func challenge_wait() -> int:
	return maxi(0, ceili(float(state.get("challenge_retry_at", 0.0)) - Time.get_unix_time_from_system()))


func start_challenge_cooldown() -> bool:
	var next := state.duplicate(true)
	next.challenge_retry_at = Time.get_unix_time_from_system() + CHALLENGE_COOLDOWN
	return _commit(next)


## 打赢这一层：层数加一；这一层的守关神仙收进队伍。返回收进来的神仙 id（没有就是空串），存档失败返回 null
func advance_layer() -> Variant:
	if not has_character():
		return null
	var next := state.duplicate(true)
	var left := layer()
	next.character.layer = left + 1
	next.erase("challenge_retry_at")
	# 蒙荫只覆盖紧接的一层，改派也只加重紧接的那一道敕；过了就擦掉
	if int(next.get("relief_layer", 0)) <= left:
		next.erase("relief_layer")
	next.erase("harder_edict")
	# 路过而没救的，记在账上。只写不读（docs/story.md §6）
	var spot: Dictionary = Places.place_of(left)
	if int(spot.get("toll", 0)) > 0 and not _narrative(next).aided_layers.has(left):
		_bump(next, "mortals_lost", int(spot.toll))
	var god := Roster.god_for_layer(left)
	var person: Dictionary = next.character
	if not god.is_empty() and not owned().has(god):
		person.owned = owned() + [god]
		var members := party()
		if members.size() < Roster.PARTY_SIZE:
			members.append(god)
		person.party = members
	else:
		god = ""
	return god if _commit(next) else null


# ── 规矩、驻留行善与叙事记录 ────────────────────────────────────────

## 第 i 条规矩在渡过第 i 个天劫之后才立，所以看已渡劫数而不是层数
func rule_unlocked(key: String) -> bool:
	var rule: Dictionary = Realm.RULES.get(key, {})
	return not rule.is_empty() and realms_cleared() >= int(rule.realm)


func unlocked_rules() -> Array[String]:
	var keys: Array[String] = []
	for key in Realm.RULES:
		if rule_unlocked(key):
			keys.append(String(key))
	return keys


func narrative() -> Dictionary:
	var record = character().get("narrative")
	return record if record is Dictionary else {}


## 旧档可能缺字段或留着旧键，取用前补齐到当前形状
static func _narrative(next: Dictionary) -> Dictionary:
	var person: Dictionary = next.character
	var saved = person.get("narrative")
	var record := Realm.new_narrative()
	if saved is Dictionary:
		var broken: Dictionary = record.rules_broken
		if saved.get("rules_broken") is Dictionary:
			broken.merge(saved.rules_broken, true)
		record.merge(saved, true)
		record["rules_broken"] = broken
	person["narrative"] = record
	return record


static func _bump(next: Dictionary, field: String, amount: int) -> void:
	var record := _narrative(next)
	record[field] = int(record.get(field, 0)) + amount


## 施加一条规矩的代价并记下违规层数。只改 next，由调用方提交
static func _apply_rule(next: Dictionary, key: String, at_layer: int) -> void:
	if not Realm.RULES.has(key):
		return
	var record := _narrative(next)
	if key == "sever":
		record.rules_broken["sever"] = true
	else:
		var layers: Array = record.rules_broken.get(key, [])
		if not layers.has(at_layer):
			layers.append(at_layer)
		record.rules_broken[key] = layers
	var penalty: Dictionary = Realm.RULES[key].get("penalty", {})
	if penalty.has("realm_delta"):
		# 境界最多退到未成炼气
		var earned := floori((at_layer - 1) / 10.0)
		next.character["realm_offset"] = maxi(-earned,
			int(next.character.get("realm_offset", 0)) + int(penalty.realm_delta))
	if penalty.has("next_jie_threshold_bonus"):
		var owed := float(next.character.get("jie_threshold_bonus", 0.0))
		next.character["jie_threshold_bonus"] = owed + float(penalty.next_jie_threshold_bonus)
	if penalty.get("harder_edict", false):
		next["harder_edict"] = true


func break_rule(key: String) -> bool:
	if not has_character() or not Realm.RULES.has(key):
		return false
	var next := state.duplicate(true)
	_apply_rule(next, key, layer())
	return _commit(next)


## 驻留本层行善：层数不前进，换灵砂谢礼和下一层的减益豁免。渡过木劫之后这是违反第一条规矩
func aid_layer() -> bool:
	if not has_character() or not Places.can_aid(layer()):
		return false
	var left := layer()
	var next := state.duplicate(true)
	var record := _narrative(next)
	var aided: Array = record.get("aided_layers", [])
	if not aided.has(left):
		aided.append(left)
		record["mortals_saved"] = int(record.get("mortals_saved", 0)) + 1
	record["aided_layers"] = aided
	next.character.silver = silver() + AID_SILVER * silver_per_kill(left)
	next["relief_layer"] = left + 1
	if rule_unlocked("no_aid"):
		_apply_rule(next, "no_aid", left)
	return _commit(next)


## 抗敕：这一层不打，敕令改派更重者。炼神之后是违反第四条规矩
func refuse_edict() -> bool:
	if not has_character():
		return false
	var next := state.duplicate(true)
	var record := _narrative(next)
	var refused: Array = record.get("edicts_refused", [])
	if not refused.has(layer()):
		refused.append(layer())
	record["edicts_refused"] = refused
	next["harder_edict"] = true
	if rule_unlocked("no_refuse"):
		_apply_rule(next, "no_refuse", layer())
	return _commit(next)


func harder_edict() -> bool:
	return bool(state.get("harder_edict", false))


## 行善换来的下一层减益豁免
func relief_pending() -> bool:
	return int(state.get("relief_layer", 0)) == layer()


func _commit(next: Dictionary) -> bool:
	if storage_error in ["存档读取失败", "旧存档备份失败"]:
		return false
	var temporary := save_path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		storage_error = "存档写入失败"
		return false
	var written := file.store_string(JSON.stringify(next))
	file.flush()
	var result := file.get_error()
	file.close()
	if not written or result != OK or DirAccess.rename_absolute(temporary, save_path) != OK:
		storage_error = "存档写入失败"
		return false
	state = next
	storage_error = ""
	return true


static func _empty_profile() -> Dictionary:
	return {"version": VERSION, "character": {}}
