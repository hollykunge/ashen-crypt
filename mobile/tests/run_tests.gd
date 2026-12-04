extends SceneTree
## 规则与表现的单元断言：godot --headless --path mobile --script res://tests/run_tests.gd

const WuXing = preload("res://scripts/rules/wuxing.gd")
const Realm = preload("res://scripts/rules/realm.gd")
const Places = preload("res://scripts/rules/places.gd")
const SideArt = preload("res://scripts/side_art.gd")
const Roster = preload("res://scripts/roster.gd")
const Profile = preload("res://scripts/profile.gd")
const Battle = preload("res://scripts/party_battle.gd")
const MonsterArt = preload("res://scripts/monster_art.gd")
const FxArt = preload("res://scripts/fx_art.gd")
const PartyPage = preload("res://scripts/party_page.gd")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	var suites := [_test_roster, _test_signs, _test_actions, _test_auto, _test_waves, _test_balance,
		_test_profile, _test_migration, _test_places, _test_rules, _test_tribulations, _test_fx_art, _test_plates]
	for suite: Callable in suites:
		_check(suite.call() == true, "测试组意外中断：%s" % suite.get_method())
	print("规则测试：%d 条断言，%d 项失败" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr(message)

func _near(actual: float, expected: float, label: String, tolerance: float = 0.000001) -> void:
	_check(absf(actual - expected) <= tolerance, "%s：实际 %.8f，预期 %.8f" % [label, actual, expected])

func _test_roster() -> bool:
	_check(Roster.ids().size() == 5 and Roster.of({}) == Roster.DEFAULT and Roster.of({"yaojing": "女神"}) == Roster.DEFAULT,
		"五只妖精，不认识的领头当青蛇")
	var elements := {}
	for id in Roster.ids():
		elements[Roster.element_of(id)] = true
	_check(elements.size() == 5, "五只妖精五行各一")
	_check(Roster.action_of("liyu") == &"block" and Roster.action_of("qingshe") == &"dodge"
		and Roster.action_of("huayao") == &"break" and Roster.action_of("huohu") == &"strike"
		and Roster.action_of("zhizhu") == &"random", "金挡、水闪、木破、火攻、土随机")
	var layers := {}
	for id in Roster.god_ids():
		var layer := int(Roster.GODS[id].layer)
		_check(layer >= 1 and layer < Battle.FINAL_LAYER and not layers.has(layer), "%s 在第 %d 层守关，层数不重复" % [Roster.name_of(id), layer])
		layers[layer] = true
		_check(Roster.god_for_layer(layer) == id, "第 %d 层打赢收 %s" % [layer, Roster.name_of(id)])
		_check(Roster.ACTIONS.has(Roster.element_of(id)), "%s 有属性动作" % Roster.name_of(id))
	_check(Roster.god_for_layer(Battle.FINAL_LAYER).is_empty(), "天门守门天王打赢封神，不入队")
	_check(Roster.body_of("qingshe") == "body_qingshe" and Roster.body_of("tudi") == Roster.BODY, "有自己皮影的用自己的，其余借底身")
	var party := Roster.default_party("zhizhu", Roster.starting_owned())
	_check(party.size() == 4 and party[0] == "zhizhu", "默认编队四人，领头站第一位")
	_check(Roster.clean_party(["huohu", "huohu", "tudi", "liyu", "qingshe", "huayao", "zhizhu"], Roster.starting_owned(), "huohu")
		== ["huohu", "liyu", "qingshe", "huayao"], "编队去重、去掉没收的、最多四人")
	_check(Roster.clean_party([], Roster.starting_owned(), "liyu")[0] == "liyu", "空编队按默认补")
	_check(PartyPage.describe("menshen").contains("金 · 挡"), "编队页写出属性和动作")
	return true

## 一场只有一只精怪、它正亮着某张招牌的战斗
func _duel(sign: StringName, members: Array = ["liyu", "qingshe", "huayao", "huohu"]) -> Battle:
	var run := Battle.new()
	run.reset(1, members, true)
	var enemy: Dictionary = run.enemies[0]
	enemy.spawn = 0.0
	enemy.sign = sign
	enemy.windup = 1.0
	enemy.windup_total = 1.0
	run.sign_in = 99.0
	return run

func _test_signs() -> bool:
	# 挡、闪：按对了化解；没按就挨打
	for case in [[&"block", 0], [&"dodge", 1]]:
		var run := _duel(case[0])
		_check(run.press(case[1]) == case[0], "按下的人出的是她的动作")
		run.step(1.1, Battle.ControlMode.MANUAL)
		_check(run.hp == run.max_hp and run.hits_taken == 0, "%s 招牌按对就不挨打" % Battle.SIGN_NAMES[case[0]])
		var idle := _duel(case[0])
		idle.step(1.1, Battle.ControlMode.MANUAL)
		_check(idle.hits_taken == 1 and idle.hp < idle.max_hp, "%s 招牌没按就挨打" % Battle.SIGN_NAMES[case[0]])
		var wrong := _duel(case[0])
		wrong.press(1 - case[1])
		wrong.step(1.1, Battle.ControlMode.MANUAL)
		_check(wrong.hits_taken == 1, "%s 招牌按错了也挨打" % Battle.SIGN_NAMES[case[0]])
	# 鲤鱼挡完撞回去，青蛇闪完下毒
	var carp := _duel(&"block")
	var boss_hp: int = carp.enemies[0].hp
	carp.press(0)
	carp.step(1.1, Battle.ControlMode.MANUAL)
	_check(carp.enemies[0].hp < boss_hp, "鲤鱼挡完还手")
	var snake := _duel(&"dodge")
	snake.press(1)
	snake.step(1.1, Battle.ControlMode.MANUAL)
	_check(float(snake.enemies[0].poison) > 0.0, "青蛇闪开后下毒")
	# 破：蓄力时破开，精怪愣住、不爆发；不破就挨重的
	var broken := _duel(&"break")
	var before: int = broken.enemies[0].hp
	broken.press(2)
	_check(broken.enemies[0].sign == &"" and broken.enemies[0].stagger > 0.0 and broken.enemies[0].hp < before, "破开蓄力：关招牌、愣住、掉血")
	broken.step(1.1, Battle.ControlMode.MANUAL)
	_check(broken.hits_taken == 0, "破开后不爆发")
	var charged := _duel(&"break")
	var hit := _duel(&"block")
	charged.step(1.1, Battle.ControlMode.MANUAL)
	hit.step(1.1, Battle.ControlMode.MANUAL)
	_check(charged.damage_taken > hit.damage_taken, "蓄力没破开比重击更疼")
	# 攻：破绽上打 2.5 倍，过了也不挨打
	var opening := _duel(&"strike")
	var plain := _duel(&"block")
	var full: int = opening.enemies[0].hp
	opening.press(3)
	plain.press(3)
	_near(float(full - opening.enemies[0].hp), roundf(Battle.base_damage(1) * Battle.OPENING), "破绽上打出 2.5 倍")
	_near(float(full - plain.enemies[0].hp), roundf(Battle.base_damage(1)), "平时攻打一倍")
	var missed := _duel(&"strike")
	missed.step(1.1, Battle.ControlMode.MANUAL)
	_check(missed.hits_taken == 0, "破绽没抓住不挨打")
	return true

func _test_actions() -> bool:
	var run := _duel(&"block")
	run.press(3)
	_check(run.press(3).is_empty(), "冷却中按不出")
	_near(float(run.party[3].cool), Battle.COOLDOWN[&"strike"] * 0.85, "火狐攻的冷却短一些")
	_check(not run.focus.is_empty() and int(run.focus.slot) == 3, "出手的人被推近")
	_check(run.press(7).is_empty() and run.press(-1).is_empty(), "空位按不出")
	# 土随机：出的一定是四种之一，冷却按随机算
	var earth := _duel(&"block", ["zhizhu"])
	var seen := {}
	for i in 40:
		earth.party[0].cool = 0.0
		earth.enemies[0].sign = &"block"
		earth.enemies[0].windup = 1.0
		earth.enemies[0].answered = &""
		var action := earth.press(0)
		_check(action in Battle.SIGNS, "土随机出的是挡闪破攻之一")
		seen[action] = true
	_check(seen.size() >= 3, "土随机真的会变")
	# 换人保留生命比例
	run.hp = run.max_hp / 2
	run.set_members(["liyu", "qingshe"])
	_check(run.party.size() == 2 and run.max_hp == 2 * Battle.member_health(1) and run.hp == run.max_hp / 2, "换人后生命按比例")
	return true

func _test_auto() -> bool:
	# 全自动：看到招牌会按对应的人；半自动只有火攻自己打
	var auto := _duel(&"block")
	auto.enemies[0].auto_at = 0.9
	auto.enemies[0].auto_miss = false
	auto.step(0.2, Battle.ControlMode.AUTOMATIC)
	_check(auto.enemies[0].answered == &"block", "全自动替玩家挡")
	var assist := _duel(&"block")
	assist.enemies[0].auto_at = 0.9
	assist.enemies[0].auto_miss = false
	assist.step(0.2, Battle.ControlMode.ASSISTED)
	_check(assist.enemies[0].answered.is_empty() and assist.party[3].cool > 0.0, "辅助只自动出攻，招牌留给玩家")
	var manual := _duel(&"block")
	manual.step(0.2, Battle.ControlMode.MANUAL)
	_check(manual.party.all(func(m: Dictionary) -> bool: return m.cool == 0.0), "手动谁都不自己出手")
	return true

func _test_waves() -> bool:
	var run := Battle.new()
	run.reset(3, Roster.starting_owned().slice(0, 4), true, "", true)
	_check(run.wave_index == 0 and run.enemies.size() == Battle.STAGE_CAP and run.wave_reserve == Battle.WAVE_SIZES[0] - Battle.STAGE_CAP,
		"连战第一波三只上台，其余候场")
	var single := Battle.new()
	single.reset(5, ["huohu"], true)
	_check(single.boss_wave() and single.enemies.size() == 1 and single.boss_name() == "土地公", "单场直接打层主；第五层层主是土地公")
	single.enemies[0].hp = 0
	single.enemies[0].spawn = 0.0
	single.step(0.016, Battle.ControlMode.MANUAL)
	_check(single.result == &"victory", "层主倒下就赢")
	var farm := Battle.new()
	farm.reset(2, ["huohu"])
	_check(not farm.challenging and farm.enemies.size() == 2, "挂机开场两只")
	farm.hp = 0
	farm.step(0.016)
	_check(farm.result.is_empty() and farm.regroup_left > 0.0, "挂机全倒不算输，重整")
	farm.step(Battle.REGROUP + 0.1)
	_check(farm.hp == farm.max_hp, "重整后满血")
	var final := Battle.new()
	final.reset(Battle.FINAL_LAYER, ["huohu"], true)
	_check(final.boss_name() == Battle.FINAL_BOSS and final.tribulation(), "第五十层是天门守门天王，也是还虚劫")
	return true

## 每张招牌都按对（全自动）稳赢；招牌一张不按、只靠火攻自己打多半输
func _test_balance() -> bool:
	var party := Roster.default_party("qingshe", Roster.starting_owned())
	var good := 0
	var passive := 0
	for layer in [1, 10, 25, 50]:
		for mode in [Battle.ControlMode.AUTOMATIC, Battle.ControlMode.ASSISTED]:
			var run := Battle.new()
			run.rng.seed = 7 + layer
			run.reset(layer, party, true, "", true)
			var t := 0.0
			while run.result.is_empty() and t < 300.0:
				run.step(1.0 / 30.0, mode)
				t += 1.0 / 30.0
			if run.result == &"victory":
				if mode == Battle.ControlMode.AUTOMATIC:
					good += 1
				else:
					passive += 1
	_check(good == 4, "招牌都按对的四层都赢（%d/4）" % good)
	_check(passive <= 2, "招牌不按的多半输（赢了 %d/4）" % passive)
	return true

func _test_profile() -> bool:
	var path := "user://test-profile-%s.json" % Crypto.new().generate_random_bytes(4).hex_encode()
	var profile := Profile.new(path)
	_check(not profile.create_character({"yaojing": "女神"}), "不认识的妖精建不了档")
	_check(profile.create_character({"yaojing": "liyu", "name": "  金鳞\n  "}), "建档")
	_check(profile.display_name() == "金鳞" and profile.leader() == "liyu", "名号去掉空白换行")
	_check(profile.owned().size() == 5 and profile.party()[0] == "liyu" and profile.party().size() == 4, "五只妖精都在，领头站第一位")
	_check(not profile.set_party(["tudi"]), "没收的人上不了阵")
	_check(not profile.set_party(["liyu", "liyu"]) and not profile.set_party([]), "不能重复、不能空")
	_check(profile.set_party(["huohu", "liyu"]), "改编队")
	profile.state.character.layer = 5
	var got = profile.advance_layer()
	_check(got == "tudi" and profile.owned().has("tudi") and profile.party() == ["huohu", "liyu", "tudi"], "打赢第五层收土地公，编队没满就站上去")
	_check(profile.layer() == 6, "层数加一")
	_check(profile.advance_layer() == "", "第六层没有神仙")
	var reread := Profile.new(path)
	reread.load_profile()
	_check(reread.party() == ["huohu", "liyu", "tudi"] and reread.owned().has("tudi"), "收人和编队存进档")
	_check(profile.recruit("menshen") and profile.party().size() == 4, "直接收人也会补进编队")
	_check(not profile.recruit("menshen"), "收过的不再收")
	var report := {"silver": 7}
	var before := profile.silver()
	profile.claim_offline(report, 1000.0)
	_check(profile.silver() == before + 7, "离线灵砂入账")
	profile.state.last_seen = 1000.0
	var away := profile.offline_report(1000.0 + 3600.0)
	_check(int(away.kills) == roundi(profile.kills_per_hour() * 0.5) and not away.has("materials"), "离线按五成算击杀，不再有材料")
	for file in [path, path + ".tmp"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)
	return true

func _test_migration() -> bool:
	var path := "user://test-migrate-%s.json" % Crypto.new().generate_random_bytes(4).hex_encode()
	var old := {"version": 4, "character": {"version": 4, "yaojing": "huayao", "day_stem": "geng", "layer": 12, "silver": 40,
		"narrative": Realm.new_narrative()}, "materials": {"geng": 9}, "items": {"a": {}}, "equipped": {"weapon": "a"}, "last_seen": 5.0}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(old))
	file.close()
	var profile := Profile.new(path)
	profile.load_profile()
	_check(profile.storage_error.is_empty() and profile.layer() == 12 and profile.silver() == 40, "v4 角色升级后留下层数和灵砂")
	_check(not profile.state.has("materials") and not profile.state.has("items"), "装备材料丢掉")
	_check(profile.leader() == "huayao" and profile.party()[0] == "huayao" and profile.owned().size() == 5, "升级后五只妖精都在，领头站第一位")
	_check(FileAccess.file_exists(path + ".v4.bak"), "旧档先备份")
	_check(int(profile.state.version) == Profile.VERSION and profile.last_seen() == 5.0, "升级到新版本，挂机时刻保留")
	for leftover in [path, path + ".tmp", path + ".v4.bak"]:
		if FileAccess.file_exists(leftover):
			DirAccess.remove_absolute(leftover)
	return true

func _test_tribulations() -> bool:
	for realm in Realm.REALMS:
		var ling := Realm.jie_ling_of(realm.layers[1])
		_check(WuXing.stem_element(ling) == realm.jie, "%s的天劫覆盖当令" % realm.name)
	var person := Realm.new_profile("huohu")
	_check(person.version == Profile.VERSION and person.silver == 0 and person.layer == 1
		and person.owned.size() == 5 and person.party[0] == "huohu"
		and person.narrative.rules_broken.has("no_calamity"), "新档案版本及初始值")
	return true

func _test_places() -> bool:
	_check(Places.PLACES.size() == 60, "六十层每层一个地方")
	_check(Places.BLOCKS.size() == 6, "六个十层段")
	var names := {}
	for layer in range(1, 61):
		var place := Places.place_of(layer)
		_check(int(place.layer) == layer, "第 %d 层的地点标回本层" % layer)
		_check(not String(place.name).is_empty(), "第 %d 层有地名" % layer)
		_check(not String(place.sight).is_empty(), "第 %d 层有灾情陈述" % layer)
		_check(not String(place.edict).is_empty(), "第 %d 层有敕令" % layer)
		_check(not String(place.region).is_empty(), "第 %d 层有地域" % layer)
		_check(not String(place.plate).is_empty(), "第 %d 层有底图分组" % layer)
		names[String(place.name)] = true
	_check(names.size() == 60, "六十个地名互不重复")
	# 前五十层能行善，天劫那一层除外 —— 焦原、沉渊这些已经是灾的终局，救不回来了。
	for layer in range(1, 51):
		var tribulation_layer := layer % 10 == 0
		_check(Places.can_aid(layer) != tribulation_layer,
			"第 %d 层%s驻留行善" % [layer, "不该能" if tribulation_layer else "该能"])
		_check(int(Places.place_of(layer).toll) > 0, "第 %d 层有待救者" % layer)
	# 待诏期替上界办事，没有可救的人，也不记伤亡。
	for layer in range(51, 61):
		_check(not Places.can_aid(layer), "第 %d 层（待诏）无行善" % layer)
		_check(int(Places.place_of(layer).toll) == 0, "第 %d 层（待诏）不记伤亡" % layer)
	# 越界回落，不崩。
	_check(Places.place_of(0).layer == 1 and Places.place_of(999).layer == 60, "层数越界回落到两端")
	return true


func _test_rules() -> bool:
	# 规矩在渡过对应天劫之后才立：第 i 条要 realms_cleared() >= i。
	var profile := Profile.new("user://test-rules.json")
	profile.state.character = Realm.new_profile("qingshe")
	_check(profile.realm_index() == 0 and not profile.rule_unlocked("no_aid"), "炼气未成则第一条规矩未立")
	profile.state.character.layer = 11
	_check(profile.realm_index() == 1 and profile.rule_unlocked("no_aid"), "渡过木劫后第一条规矩生效")
	_check(not profile.rule_unlocked("no_calamity"), "第二条规矩要到筑基")
	profile.state.character.layer = 21
	_check(profile.unlocked_rules().size() == 2, "第 21 层在身两条规矩")
	profile.state.character.layer = 60
	_check(profile.unlocked_rules().size() == 5, "第 60 层五条规矩俱在")

	# 境界 −1，而层数不退。
	profile.state.character.layer = 21
	var before_realm: String = profile.realm().name
	Profile._apply_rule(profile.state, "no_aid", 21)
	_check(profile.layer() == 21, "违规不退层数")
	_check(profile.realm_index() == 1 and profile.realm().name != before_realm, "违规退一个境界")
	_check(profile.narrative().rules_broken.no_aid == [21], "违规层数记进存档")

	# 境界最多退到未成炼气，offset 不无限累积。
	for _i in range(6):
		Profile._apply_rule(profile.state, "no_aid", 21)
	_check(profile.realm_index() == 0, "境界退到底就不再退")
	_check(int(profile.state.character.realm_offset) == -2, "offset 夹在已挣得的境界数上")

	# 门槛加成按规矩累加（目前只写不读，渡劫门槛尚未在战斗里生效）。
	Profile._apply_rule(profile.state, "no_calamity", 25)
	_near(float(profile.character().jie_threshold_bonus), 0.10, "逆天灾抬高下一劫门槛")
	_check(profile.narrative().rules_broken.no_calamity == [25], "逆天灾也记层数")

	# sever 是布尔，不是层数列表。
	Profile._apply_rule(profile.state, "sever", 60)
	_check(profile.narrative().rules_broken.sever == true, "尽忘人间记为布尔")
	return true


func _test_fx_art() -> bool:
	_near(FxArt.ART_HEIGHT, MonsterArt.STANDING_HEIGHT, "特效像素与精怪像素同一张网格")
	for kind in FxArt.SHEETS:
		var sheet: Dictionary = FxArt.SHEETS[kind]
		var cell: Vector2i = sheet.cell
		var texture: Texture2D = sheet.texture
		var texel: int = sheet.get("texel", 1)
		_check(Vector2i(texture.get_size()) == Vector2i(cell.x * int(sheet.frames), cell.y * FxArt.ROWS.size()) * texel,
			"%s 图集尺寸 = 帧数 × 五行行数（乘清晰度倍数）" % kind)
		var pivot: Vector2 = sheet.pivot
		_check(Rect2(Vector2.ZERO, Vector2(cell)).has_point(pivot), "%s 锚点落在格内" % kind)
		var image := texture.get_image()
		if image.is_compressed():
			image.decompress()
		for element in FxArt.ROWS:
			var first := image.get_region(Rect2i(FxArt.region(kind, element, 0)))
			_check(first.get_used_rect().size != Vector2i.ZERO, "%s 的 %s 行第一帧有画" % [kind, element])
		_check(FxArt.frame_at(kind, -1.0) == 0 and FxArt.frame_at(kind, 1.0) == int(sheet.frames) - 1,
			"%s 播放进度夹在帧数内" % kind)
	_check(FxArt.row_of("huo") == 3 and FxArt.row_of("") == FxArt.ROWS.size() - 1
		and FxArt.row_of("未知") == FxArt.ROWS.size() - 1, "认不得的五行落到空手那一行")

	return true

func _test_plates() -> bool:
	# 每个地域都有自己的长卷，而且真出了图：足够长、手机装得下、地面线在合理范围。
	for block in Places.BLOCKS:
		_check(SideArt.PLATES.has(String(block.plate)), "%s 地域有长卷配置" % block.plate)
	for key in SideArt.PLATES:
		var spec: Dictionary = SideArt.PLATES[key]
		_check(ResourceLoader.exists(spec.path), "%s 长卷已出图" % key)
		if not ResourceLoader.exists(spec.path):
			continue
		var size: Vector2 = (load(spec.path) as Texture2D).get_size()
		_check(size.x <= 8192.0, "%s 长卷宽 %d，不超过手机常见的贴图上限" % [key, size.x])
		_check(size.x / size.y >= 6.0, "%s 长卷够长（宽高比 %.1f）" % [key, size.x / size.y])
		_check(float(spec.floor) > 0.5 and float(spec.floor) < 0.95, "%s 地面线落在下半幅" % key)
		_check(StringName(spec.weather) in [&"snow", &"rain", &"ash", &"dust", &"grit", &"mist"], "%s 天气有画法" % key)
	# 一个地域十层沿长卷从左走到右，天劫那层在最右，换地域从头开始。
	_near(SideArt.plate_progress(1), 0.0, "第 1 层在长卷最左")
	_near(SideArt.plate_progress(10), 1.0, "木劫那层在长卷最右")
	_near(SideArt.plate_progress(11), 0.0, "进入筑基换新长卷，从头开始")
	_near(SideArt.plate_progress(15), 4.0 / 9.0, "第 15 层在长卷中段")
	_near(SideArt.plate_progress(60), 1.0, "待诏期最后一层在最右")
	_check(SideArt.plate_for(3).key == "drought" and SideArt.plate_for(25).key == "mine"
		and SideArt.plate_for(57).key == "court", "层号对上地域长卷")
	_check(SideArt._plate_cache.size() == 1, "长卷只常驻当前一张")
	return true

