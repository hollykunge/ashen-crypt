extends RefCounted
## 横版小队战斗（设定见 docs/yaojing-story.md「队伍与战斗」）。
## 左边最多四人站一排，右边精怪。敌人出招前先亮招牌：重击亮「挡」、横扫亮「闪」、护体蓄力亮「破」、
## 露破绽亮「攻」。按队里对应属性的角色：按对了化解或打出大伤害，按错或没按就挨打。
## 每个角色只有一个动作（金挡、水闪、木破、火攻、土随机），四个按钮一个对一个上阵角色。
## 这里只管结算，画面在 party_stage.gd。

signal feedback(cue: StringName)
signal enemy_slain(boss: bool)

const Roster = preload("res://scripts/roster.gd")
const WuXing = preload("res://scripts/rules/wuxing.gd")
const Realm = preload("res://scripts/rules/realm.gd")

## 十天干精怪：art 是 monster_art.gd 的图集序号，windup 是亮招牌时长的倍率，vitality/force 是血量、伤害倍率
const ARCHETYPES := {
	"jia": {"name": "藤巨妖", "art": 0, "vitality": 1.06, "force": 1.0, "windup": 1.02},
	"yi": {"name": "缠藤精", "art": 0, "vitality": 0.94, "force": 0.91, "windup": 0.95},
	"bing": {"name": "火狐", "art": 1, "vitality": 0.92, "force": 1.11, "windup": 0.92},
	"ding": {"name": "烬祟", "art": 1, "vitality": 0.88, "force": 1.04, "windup": 0.96},
	"wu": {"name": "磐石精", "art": 2, "vitality": 1.20, "force": 1.10, "windup": 1.08},
	"ji": {"name": "蚀壤精", "art": 2, "vitality": 1.12, "force": 1.04, "windup": 1.04},
	"geng": {"name": "岳卫", "art": 2, "vitality": 1.15, "force": 1.10, "windup": 1.04},
	"xin": {"name": "刃魈", "art": 0, "vitality": 0.90, "force": 1.14, "windup": 0.90},
	"ren": {"name": "激流妖", "art": 0, "vitality": 0.98, "force": 0.99, "windup": 1.0},
	"gui": {"name": "寒魄", "art": 1, "vitality": 0.94, "force": 1.03, "windup": 0.95}
}
## 天门守关：打赢即封神
const FINAL_LAYER := 50
const FINAL_BOSS := "守门天王"

enum ControlMode { MANUAL, ASSISTED, AUTOMATIC }

## 招牌
const SIGNS := [&"block", &"dodge", &"break", &"strike"]
const SIGN_NAMES := {&"block": "挡", &"dodge": "闪", &"break": "破", &"strike": "攻"}
## 招牌后面是什么招（界面提示用）
const SIGN_MOVES := {&"block": "重击", &"dodge": "横扫", &"break": "蓄力", &"strike": "破绽"}
const MINION_SIGNS := {&"block": 4, &"dodge": 4, &"strike": 2}
const BOSS_SIGNS := {&"block": 3, &"dodge": 3, &"break": 2, &"strike": 2}

## 连战每层三波：两波小怪，最后一波是层主。台上同时最多三只，多的在幕后候着
const WAVE_SIZES := [5, 7, 1]
const STAGE_CAP := 3
const FARM_CROWD := 2
const FARM_SPAWN_INTERVAL := 0.8
const WAVE_BREAK := 0.9
const SPAWN_TIME := 0.5

## 亮招牌的秒数（再乘精怪倍率和层数折减）、两次招牌之间的空档
const WINDUP := {"minion": 1.55, "boss": 1.35, "tribulation": 1.2}
const SIGN_GAP := {"minion": 0.85, "boss": 0.55}
## 各动作的冷却秒数（再乘角色的 cooldown 小效果）
const COOLDOWN := {&"strike": 1.2, &"block": 1.8, &"dodge": 1.8, &"break": 2.4, &"random": 1.8}
## 一次出手的动作时长、镜头推近她的时长
const ACT_TIME := 0.55
const FOCUS_TIME := 0.6
## 打中破绽、破开护体的倍率；没护体时破只打这么多；挡闪化解后还手的基础倍率；蓄力没破开的爆发倍率
const OPENING := 2.5
const BREAK_HIT := 1.2
const BREAK_IDLE := 0.5
const COUNTER := 0.6
const CHARGED := 1.6
## 土属性随机出招，各项打个折
const EARTH_POWER := 0.8
## 破开护体后精怪愣住的秒数；破绽被打中后愣住的秒数
const BREAK_STAGGER := 1.4
const OPENING_STAGGER := 0.6
## 青蛇闪开后的毒：秒数、每秒伤害（相对出手伤害）
const POISON_TIME := 3.0
const POISON_RATE := 0.25
## 自动出手：看到招牌后隔多久按、挂机有多大概率按漏
const REACT := Vector2(0.3, 0.7)
const MISS_FARM := 0.15
const MISS_AUTO := 0.08
## 队伍全倒后挂机重整的秒数
const REGROUP := 2.0

const MAX_PULSES := 12
const HITSTOP := {&"hit": 0.04, &"crit": 0.08, &"kill": 0.06, &"boss_kill": 0.18, &"hurt": 0.05}

var dungeon_layer := 1
var challenging := false
var continuous := false
var wave_index := 0
var wave_reserve := 0
var advancing := false
var advance_left := 0.0
var encounter_stem := "jia"
var archetype: Dictionary = ARCHETYPES.jia
## 这一层的层主：神仙 id（打赢收进队伍）或空串
var boss_god := ""
var result: StringName
var hp := 1
var max_hp := 1
var kills := 0
var hits_taken := 0
var damage_taken := 0
var elapsed := 0.0
var hitstop := 0.0
var regroup_left := 0.0
var spawn_in := 0.0
var sign_in := 0.0
var serial_counter := 0
## 刚出手的那个人：{"slot": 第几位, "left": 剩余秒数}；画面推近她、压暗背景
var focus := {}

var party: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var fallen_enemies: Array[Dictionary] = []
var effects: Array[Dictionary] = []
var popups: Array[Dictionary] = []
## 给画面层用的打击事件：震屏、闪白，不参与结算
var pulses: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.randomize()


## 开一场：layer 层数；members 上阵角色 id（最多四个）；boss_fight 打层主（手动）；
## stem 指定精怪的天干（渡劫用劫气），空串按本层地气；continuous_route 连战三波
func reset(layer: int, members: Array, boss_fight := false, stem := "", continuous_route := false) -> void:
	dungeon_layer = maxi(1, layer)
	challenging = boss_fight
	continuous = boss_fight and continuous_route
	encounter_stem = WuXing.ling_of(dungeon_layer) if stem.is_empty() else stem
	archetype = ARCHETYPES.get(encounter_stem, ARCHETYPES.jia)
	boss_god = Roster.god_for_layer(dungeon_layer) if boss_fight else ""
	wave_index = 0 if continuous else WAVE_SIZES.size() - 1 if boss_fight else 0
	wave_reserve = 0
	advancing = false
	advance_left = 0.0
	result = &""
	kills = 0
	hits_taken = 0
	damage_taken = 0
	hitstop = 0.0
	regroup_left = 0.0
	serial_counter = 0
	focus = {}
	enemies.clear()
	fallen_enemies.clear()
	effects.clear()
	popups.clear()
	pulses.clear()
	_set_party(members)
	hp = max_hp
	sign_in = 1.0
	if challenging:
		_spawn_wave()
	else:
		_spawn_enemy(0.3)
		_spawn_enemy(0.55)
		spawn_in = FARM_SPAWN_INTERVAL


## 换人（编队页改了阵容）：生命按比例保留
func set_members(members: Array) -> void:
	var ratio := float(hp) / float(maxi(max_hp, 1))
	_set_party(members)
	hp = maxi(1, roundi(ratio * max_hp))


func _set_party(members: Array) -> void:
	party.clear()
	for id in members:
		var key := String(id)
		if not Roster.has(key) or party.size() >= Roster.PARTY_SIZE:
			continue
		party.append({"id": key, "name": Roster.name_of(key), "element": Roster.element_of(key),
			"action": Roster.action_of(key), "traits": Roster.traits_of(key), "cool": 0.0, "cool_total": 0.0,
			"act": &"", "act_t": -1.0, "hurt_t": -1.0})
	max_hp = maxi(1, party.size() * member_health(dungeon_layer))


static func member_health(layer: int) -> int:
	return roundi(50.0 + 2.0 * float(layer - 1))


static func base_damage(layer: int) -> float:
	return 30.0 + 2.2 * float(layer - 1)


func boss_wave() -> bool:
	return challenging and wave_index == WAVE_SIZES.size() - 1


func boss_name() -> String:
	if not boss_god.is_empty():
		return Roster.name_of(boss_god)
	if challenging and dungeon_layer == FINAL_LAYER:
		return FINAL_BOSS
	return String(archetype.name)


func tribulation() -> bool:
	return challenging and not Realm.jie_ling_of(dungeon_layer).is_empty()


## 正在亮招牌的那只；没有就是空字典
func telegraph() -> Dictionary:
	for enemy in enemies:
		if enemy.spawn <= 0.0 and enemy.hp > 0 and enemy.sign != &"" and enemy.windup > 0.0:
			return enemy
	return {}


## 按下第 slot 位的角色。返回她这次实际出的动作（土随机出的是哪个），没出手返回空
func press(slot: int) -> StringName:
	if slot < 0 or slot >= party.size() or not result.is_empty() or regroup_left > 0.0:
		return &""
	var member: Dictionary = party[slot]
	if member.cool > 0.0:
		return &""
	var traits: Dictionary = member.traits
	var action: StringName = member.action
	var power := float(traits.get("power", 1.0))
	if action == &"random":
		action = SIGNS[rng.randi_range(0, SIGNS.size() - 1)]
		power *= EARTH_POWER
	member.cool = float(COOLDOWN[member.action]) * float(traits.get("cooldown", 1.0))
	member.cool_total = member.cool
	member.act = action
	member.act_t = 0.0
	focus = {"slot": slot, "left": FOCUS_TIME}
	var target := telegraph()
	if target.is_empty():
		target = _front_enemy()
	var hit := base_damage(dungeon_layer) * power
	match action:
		&"strike":
			if target.is_empty():
				return action
			if target.sign == &"strike" and target.windup > 0.0:
				_close_sign(target, OPENING_STAGGER)
				_popup_enemy(target, "破绽", &"call")
				_damage_enemy(target, hit * OPENING, true, member)
			else:
				_damage_enemy(target, hit, false, member)
			feedback.emit(&"attack")
		&"break":
			if target.is_empty():
				return action
			if target.sign == &"break" and target.windup > 0.0:
				_close_sign(target, BREAK_STAGGER)
				_popup_enemy(target, "破", &"call")
				_damage_enemy(target, hit * BREAK_HIT, true, member)
				var heal := roundi(float(traits.get("heal", 0.0)) * max_hp)
				if heal > 0:
					hp = mini(max_hp, hp + heal)
					_popup_party(slot, "+%d" % heal, &"heal")
			else:
				_damage_enemy(target, hit * BREAK_IDLE, false, member)
			feedback.emit(&"skill")
		&"block", &"dodge":
			if not target.is_empty() and target.sign == action and target.windup > 0.0 and target.answered.is_empty():
				target.answered = action
				target.answer_slot = slot
				target.answer_power = power
				_popup_party(slot, SIGN_NAMES[action], &"call")
			feedback.emit(&"tactic")
	_effect(action, slot, target)
	return action


func _front_enemy() -> Dictionary:
	var best := {}
	for enemy in enemies:
		if enemy.spawn > 0.0 or enemy.hp <= 0:
			continue
		if best.is_empty() or enemy.slot < best.slot:
			best = enemy
	return best


## 推进一帧。mode 是 ControlMode：手动全靠玩家按；半自动火属性自己打、化解靠玩家；全自动都交给电脑。
## 挂机总是全自动。
func step(delta: float, mode: int = ControlMode.AUTOMATIC) -> void:
	elapsed += delta
	_age_visuals(delta)
	if not result.is_empty():
		return
	if hitstop > 0.0:
		hitstop = maxf(0.0, hitstop - delta)
		delta *= 0.15
	for member in party:
		member.cool = maxf(0.0, member.cool - delta)
		if member.act_t >= 0.0:
			member.act_t += delta
			if member.act_t >= ACT_TIME:
				member.act_t = -1.0
				member.act = &""
		if member.hurt_t >= 0.0:
			member.hurt_t += delta
			if member.hurt_t >= ACT_TIME:
				member.hurt_t = -1.0
	if regroup_left > 0.0:
		regroup_left = maxf(0.0, regroup_left - delta)
		if regroup_left == 0.0:
			hp = max_hp
			_popup_party(0, "重整", &"call")
		return
	if advancing:
		advance_left -= delta
		if advance_left <= 0.0:
			advancing = false
			wave_index += 1
			_spawn_wave()
		return
	for enemy in enemies:
		_step_enemy(enemy, delta)
	_bury_dead()
	if not result.is_empty():
		return
	_schedule_sign(delta)
	if mode != ControlMode.MANUAL or not challenging:
		_auto_play(ControlMode.AUTOMATIC if not challenging else mode)
	if challenging:
		_advance_waves()
	else:
		spawn_in -= delta
		var alive := 0
		for enemy in enemies:
			if enemy.hp > 0:
				alive += 1
		if spawn_in <= 0.0 and alive < FARM_CROWD:
			_spawn_enemy(0.2)
			spawn_in = FARM_SPAWN_INTERVAL
	if hp <= 0:
		hp = 0
		if challenging:
			result = &"defeat"
			feedback.emit(&"defeat")
		else:
			regroup_left = REGROUP
			for enemy in enemies:
				_close_sign(enemy, 0.0)


func _age_visuals(delta: float) -> void:
	if not focus.is_empty():
		focus.left -= delta
		if focus.left <= 0.0:
			focus = {}
	for i in range(popups.size() - 1, -1, -1):
		popups[i].life -= delta
		if popups[i].life <= 0.0:
			popups.remove_at(i)
	for i in range(effects.size() - 1, -1, -1):
		effects[i].life -= delta
		if effects[i].life <= 0.0:
			effects.remove_at(i)
	for i in range(fallen_enemies.size() - 1, -1, -1):
		fallen_enemies[i].age += delta
		if fallen_enemies[i].age > 0.8:
			fallen_enemies.remove_at(i)


func _step_enemy(enemy: Dictionary, delta: float) -> void:
	enemy.hit = maxf(0.0, enemy.hit - delta)
	enemy.strike_t = maxf(0.0, enemy.strike_t - delta)
	if enemy.spawn > 0.0:
		enemy.spawn = maxf(0.0, enemy.spawn - delta)
		return
	if enemy.hp <= 0:
		return
	if enemy.poison > 0.0:
		enemy.poison = maxf(0.0, enemy.poison - delta)
		enemy.poison_acc += float(enemy.poison_rate) * delta
		if enemy.poison_acc >= 1.0:
			var tick := floori(enemy.poison_acc)
			enemy.poison_acc -= tick
			enemy.hp = maxi(0, enemy.hp - tick)
	if enemy.stagger > 0.0:
		enemy.stagger = maxf(0.0, enemy.stagger - delta)
		return
	if enemy.sign == &"" or enemy.windup <= 0.0:
		return
	enemy.windup = maxf(0.0, enemy.windup - delta)
	if enemy.windup > 0.0:
		return
	_resolve(enemy)


## 招牌到点：看队伍有没有按对
func _resolve(enemy: Dictionary) -> void:
	var sign: StringName = enemy.sign
	enemy.sign = &""
	enemy.strike_t = 0.3
	match sign:
		&"strike":
			# 破绽没抓住就过去了，不挨打
			pass
		&"block", &"dodge":
			if enemy.answered == sign:
				var slot: int = enemy.answer_slot
				_popup_party(slot, "挡住" if sign == &"block" else "闪开", &"call")
				_effect(&"guard" if sign == &"block" else &"evade", slot, enemy)
				var member: Dictionary = party[slot] if slot < party.size() else {}
				var counter := float(member.get("traits", {}).get("counter", 0.0))
				if counter > 0.0:
					_damage_enemy(enemy, base_damage(dungeon_layer) * COUNTER * counter * float(enemy.answer_power), false, member)
				if sign == &"dodge" and member.get("traits", {}).get("poison", false):
					enemy.poison = POISON_TIME
					enemy.poison_rate = base_damage(dungeon_layer) * POISON_RATE
				feedback.emit(&"parry")
			else:
				_hurt_party(enemy, 1.0)
		&"break":
			_hurt_party(enemy, CHARGED)
	enemy.answered = &""


func _hurt_party(enemy: Dictionary, multiplier: float) -> void:
	var damage := maxi(1, roundi(float(enemy.damage) * multiplier))
	hp -= damage
	hits_taken += 1
	damage_taken += damage
	var slot := rng.randi_range(0, maxi(party.size() - 1, 0))
	if slot < party.size():
		party[slot].hurt_t = 0.0
	_popup_party(slot, "-%d" % damage, &"hurt")
	_pulse(&"hurt", 1.0 if enemy.boss else 0.5)
	hitstop = maxf(hitstop, HITSTOP[&"hurt"])
	feedback.emit(&"hurt")


## 关掉招牌，精怪愣住 stagger 秒
func _close_sign(enemy: Dictionary, stagger: float) -> void:
	enemy.sign = &""
	enemy.windup = 0.0
	enemy.answered = &""
	enemy.stagger = maxf(enemy.stagger, stagger)


func _schedule_sign(delta: float) -> void:
	if not telegraph().is_empty():
		return
	sign_in -= delta
	if sign_in > 0.0:
		return
	var ready: Array[Dictionary] = []
	for enemy in enemies:
		if enemy.spawn <= 0.0 and enemy.hp > 0 and enemy.stagger <= 0.0 and enemy.strike_t <= 0.0:
			ready.append(enemy)
	if ready.is_empty():
		return
	var enemy: Dictionary = ready[rng.randi_range(0, ready.size() - 1)]
	enemy.sign = _pick_sign(BOSS_SIGNS if enemy.boss else MINION_SIGNS)
	var kind := "tribulation" if enemy.boss and tribulation() else ("boss" if enemy.boss else "minion")
	var shrink := maxf(0.75, 1.0 - float(dungeon_layer - 1) * 0.005)
	enemy.windup = float(WINDUP[kind]) * float(archetype.windup) * shrink
	enemy.windup_total = enemy.windup
	enemy.answered = &""
	var miss := MISS_FARM if not challenging else MISS_AUTO
	enemy.auto_at = enemy.windup - rng.randf_range(REACT.x, REACT.y)
	enemy.auto_miss = rng.randf() < miss
	sign_in = float(SIGN_GAP["boss" if enemy.boss else "minion"])
	feedback.emit(&"warn")


func _pick_sign(weights: Dictionary) -> StringName:
	var total := 0
	for key in weights:
		total += int(weights[key])
	var roll := rng.randi_range(1, total)
	for key in weights:
		roll -= int(weights[key])
		if roll <= 0:
			return key
	return &"block"


## 电脑替玩家按。mode 半自动：只有火属性自己打；全自动：招牌也按
func _auto_play(mode: int) -> void:
	var target := telegraph()
	var answering := mode == ControlMode.AUTOMATIC
	if answering and not target.is_empty() and target.answered.is_empty() and not target.auto_miss \
			and target.windup <= target.auto_at:
		var slot := _ready_member(target.sign)
		if slot < 0 and target.sign != &"strike":
			slot = _ready_member(&"random")
		if slot >= 0:
			press(slot)
			target.auto_miss = true  # 一张招牌只按一次
			return
	# 攻：有破绽留着打破绽，没有就有空就打
	var waiting_opening: bool = not target.is_empty() and target.sign == &"strike" and answering \
			and not target.auto_miss and target.windup > target.auto_at
	if waiting_opening:
		return
	for slot in party.size():
		if party[slot].action == &"strike" and party[slot].cool <= 0.0 and not _front_enemy().is_empty():
			press(slot)
			return


func _ready_member(action: StringName) -> int:
	for slot in party.size():
		if party[slot].action == action and party[slot].cool <= 0.0:
			return slot
	return -1


func _damage_enemy(enemy: Dictionary, amount: float, critical: bool, member: Dictionary) -> void:
	var damage := maxi(1, roundi(amount))
	enemy.hp = maxi(0, enemy.hp - damage)
	enemy.hit = 0.18
	_popup_enemy(enemy, str(damage), &"crit" if critical else &"damage")
	_pulse(&"crit" if critical else &"hit", 1.0 if critical else 0.45)
	hitstop = maxf(hitstop, HITSTOP[&"crit" if critical else &"hit"])
	if member.has("element"):
		effects.append({"type": &"impact", "element": member.element, "enemy": enemy.serial, "critical": critical,
			"life": 0.35, "duration": 0.35})


func _bury_dead() -> void:
	for i in range(enemies.size() - 1, -1, -1):
		var enemy: Dictionary = enemies[i]
		if enemy.hp > 0 or enemy.spawn > 0.0:
			continue
		enemies.remove_at(i)
		kills += 1
		fallen_enemies.append({"art": enemy.art, "slot": enemy.slot, "size": enemy.size, "boss": enemy.boss, "age": 0.0})
		hitstop = maxf(hitstop, HITSTOP[&"boss_kill" if enemy.boss else &"kill"])
		_pulse(&"kill", 1.0 if enemy.boss else 0.6)
		feedback.emit(&"kill")
		enemy_slain.emit(enemy.boss)
		if challenging and wave_reserve > 0:
			wave_reserve -= 1
			_spawn_enemy(0.35, enemy.slot)


func _advance_waves() -> void:
	for enemy in enemies:
		if enemy.hp > 0:
			return
	if wave_reserve > 0:
		return
	if boss_wave():
		result = &"victory"
		feedback.emit(&"victory")
		return
	advancing = true
	advance_left = WAVE_BREAK


func _spawn_wave() -> void:
	if boss_wave():
		_spawn_enemy(0.6, 1)
		sign_in = 1.2
		return
	var count: int = WAVE_SIZES[wave_index]
	var on_stage := mini(count, STAGE_CAP)
	for slot in on_stage:
		_spawn_enemy(0.25 + slot * 0.1, slot)
	wave_reserve = count - on_stage
	sign_in = 1.0


func _spawn_enemy(delay: float, slot := -1) -> void:
	var strong := boss_wave()
	var growth := float(dungeon_layer - 1)
	var health := (67.0 + growth * 2.2) * 0.55 if not strong else (245.0 + growth * 11.0) * 1.6
	var damage := (7.5 + growth * 0.36) * 1.4 if not strong else 35.0 + growth * 1.25
	if strong and tribulation():
		health *= 1.6
		damage *= 1.24
	if slot < 0:
		slot = _free_slot()
	var max_health := maxi(1, roundi(health * float(archetype.vitality)))
	var size := 118.0 if strong and tribulation() else (107.0 if strong else 56.0 * (0.92 + 0.08 * float(serial_counter % 3)))
	enemies.append({"serial": serial_counter, "slot": slot, "art": archetype.art, "boss": strong,
		"name": boss_name() if strong else String(archetype.name), "hp": max_health, "max_hp": max_health,
		"damage": maxi(1, roundi(damage * float(archetype.force))), "size": size, "spawn": delay,
		"sign": &"", "windup": 0.0, "windup_total": 1.0, "answered": &"", "answer_slot": -1, "answer_power": 1.0,
		"auto_at": 0.0, "auto_miss": false, "stagger": 0.0, "hit": 0.0, "strike_t": 0.0,
		"poison": 0.0, "poison_rate": 0.0, "poison_acc": 0.0})
	serial_counter += 1


func _free_slot() -> int:
	for slot in STAGE_CAP:
		var taken := false
		for enemy in enemies:
			if enemy.slot == slot:
				taken = true
		if not taken:
			return slot
	return STAGE_CAP - 1


func _popup_enemy(enemy: Dictionary, text: String, kind: StringName) -> void:
	popups.append({"text": text, "kind": kind, "enemy": enemy.serial, "slot": enemy.slot, "life": 0.9})


func _popup_party(slot: int, text: String, kind: StringName) -> void:
	popups.append({"text": text, "kind": kind, "member": slot, "life": 0.9})


func _effect(action: StringName, slot: int, target: Dictionary) -> void:
	var element: String = party[slot].element if slot < party.size() else ""
	effects.append({"type": action, "member": slot, "element": element,
		"enemy": target.get("serial", -1), "life": ACT_TIME, "duration": ACT_TIME})


func _pulse(kind: StringName, power: float) -> void:
	if pulses.size() >= MAX_PULSES:
		pulses.pop_front()
	pulses.append({"kind": kind, "power": power * (1.0 if challenging else 0.5)})
