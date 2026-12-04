extends SceneTree
## 实玩流程：从标题页一路点到挂机、编队、连战、收服神仙、渡劫、多角色与离线收益、设置。
## godot --headless --path mobile --script res://tests/run_playthrough.gd

const Main = preload("res://main.tscn")
const Profile = preload("res://scripts/profile.gd")
const Battle = preload("res://scripts/party_battle.gd")
const Roster = preload("res://scripts/roster.gd")
var save_path := "user://test-playthrough-" + Crypto.new().generate_random_bytes(6).hex_encode() + ".json"
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = _new_game(save_path)
	await process_frame
	_check(_play(game) == true, "流程测试完整执行")
	_check(_test_recruit() == true, "收服神仙流程完整执行")
	_check(_test_tribulation() == true, "天劫流程完整执行")
	_check(_test_relief() == true, "驻留行善流程完整执行")
	_check(_test_roster(game) == true, "多角色、离线收益与角色信息流程完整执行")
	_test_settings(game)
	for base in [save_path, save_path + ".recruit", save_path + ".jie", save_path + ".relief"]:
		for slot in range(Profile.MAX_CHARACTERS):
			var slot_file := Profile.slot_path(slot, base)
			for path in [slot_file, slot_file + ".tmp"]:
				if FileAccess.file_exists(path):
					DirAccess.remove_absolute(path)
	if FileAccess.file_exists(save_path + ".settings"):
		DirAccess.remove_absolute(save_path + ".settings")
	print("实玩流程：%d 项失败" % failures)
	quit(1 if failures else 0)

func _new_game(base: String):
	var game = Main.instantiate()
	game.settings_path = save_path + ".settings"
	game.save_base = base
	root.add_child(game)
	game.set_physics_process(false)
	return game

func _play(game) -> bool:
	_check(game.state == &"title" and game.title_page.visible and not game.battle.visible, "开机先看到标题页")
	_check(_press(game, "进入游戏") and game.state == &"roster" and game.roster_page.visible, "标题页进入选角页")
	_check(_count_text(game.roster_page, "创建角色") == Profile.MAX_CHARACTERS, "没有存档时三个角色位都是空的")
	if not _check(_press(game, "创建角色") and game.state == &"selection" and game.active_slot == 0, "空位进入创角"):
		return false
	_check(_press_prefix(game, "火狐精 · ") and game.selection.draft.yaojing == "huohu"
		and game.selection.portrait_tag.text.contains("火 · 攻"), "创角页可选火狐精，写出属性和动作")
	if not _check(_press(game, "入山") and game.profile.has_character() and game.state == &"farm", "创角后自动进入挂机"):
		return false
	_check(game.profile.party()[0] == "huohu" and game.run.party.size() == 4, "火狐领头，四人上阵")
	_check(not game.boss_controls.visible and game.pouch.visible, "挂机不显示出手按钮")
	_ticks(game, 900)
	_check(game.state == &"farm" and game.run.result.is_empty() and game.profile.layer() == 1 and game.run.kills > 0,
		"挂机自动打，不推进、不结算")
	game.run.hp = 0
	_ticks(game, 1)
	_ticks(game, roundi(Battle.REGROUP * 60.0) + 2)
	_check(game.run.hp == game.run.max_hp and game.state == &"farm", "挂机全倒后重整满血")

	# 编队：点一个下来、再点一个上去
	if not _check(_press_named(game, "编队") and game.state == &"party" and game.party_page.visible, "挂机途中打开编队"):
		return false
	var page = game.party_page
	page._toggle("liyu")
	_check(page.picked.size() == 3 and not page.picked.has("liyu"), "点已上阵的就下来")
	page._toggle("liyu")
	_check(page.picked.size() == 4 and page.picked[3] == "liyu", "点没上阵的站到队尾")
	page._toggle("zhizhu")
	_check(page.status.text.contains("四人"), "满四人再点会提示")
	_check(_press(page, "完成") and game.state == &"farm" and game.run.party[3].id == "liyu"
		and game.profile.party()[3] == "liyu", "编队存档，回到挂机就换人")

	# 连战：先看地点告示，接敕进战斗
	if not _check(_press_named(game, "开始连战 · 第1层") and game.state == &"place_notice", "主动挑战先看地点告示"):
		return false
	if not _check(_take_edict(game) and game.state == &"boss" and game.run.continuous and game.boss_controls.visible,
			"接敕进入连战"):
		return false
	var visible_buttons := 0
	for action in game.MEMBER_ACTIONS:
		if game.action_buttons[action].visible:
			visible_buttons += 1
	_check(visible_buttons == 4 and game.action_buttons[&"m0"].text.begins_with("攻"), "四个出手按钮，第一个是火狐的攻")
	# 键盘 J 按第一位
	game.run.enemies[0].spawn = 0.0
	_ticks(game, 1)
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_J
	game._input(key)
	_check(game.run.party[0].cool > 0.0, "键盘 J 按第一位")
	if not _check(_fight(game, 2) and game.profile.layer() == 2, "照着招牌按，打完三波过层"):
		return false
	_check(game.state in [&"next_layer", &"boss"], "连战接着打下一层")
	_press_named(game, "停止连战")
	_ticks(game, 1)
	_check(game.state == &"farm", "停止连战回到挂机")

	# 打输了回挂机调息
	_press_named(game, "开始连战 · 第2层")
	_take_edict(game)
	game.run.hp = 0
	_ticks(game, 1)
	_check(game.state == &"farm" and game.profile.challenge_wait() > 0 and game.profile.layer() == 2, "打输了回挂机，要调息")
	return true

## 按招牌出手：亮什么就按队里对应的人，没招牌就让火属性打。打到层数到 until 为止
func _fight(game, until: int) -> bool:
	for _frame in range(60 * 240):
		if game.profile.layer() >= until:
			return true
		if game.state == &"boss":
			var target: Dictionary = game.run.telegraph()
			for slot in game.run.party.size():
				var member: Dictionary = game.run.party[slot]
				if member.cool > 0.0:
					continue
				if not target.is_empty() and target.answered.is_empty() and member.action == target.sign:
					game._press_member(slot)
					break
				if member.action == &"strike" and (target.is_empty() or target.sign == &"strike"):
					game._press_member(slot)
					break
		elif game.state == &"farm":
			return game.profile.layer() >= until
		_ticks(game, 1)
	return false

func _test_recruit() -> bool:
	var game = _new_game(save_path + ".recruit")
	_to_creator(game)
	_press(game, "入山")
	_set_layer(game, 5)
	game.challenge_button.pressed.emit()
	_take_edict(game)
	if not _check(_fight(game, 6), "打完第五层"):
		game.queue_free()
		return false
	_check(game.state == &"farm" and game.banner_title.text == "收服土地公", "收服神仙就停下连战，正中报一声")
	_check(game.profile.owned().has("tudi") and game.profile.party().size() == 4 and not game.profile.party().has("tudi"),
		"土地公收进队伍；编队满了先不上阵")
	_press_named(game, "编队")
	game.party_page._toggle(game.profile.party()[3])
	game.party_page._toggle("tudi")
	_press(game.party_page, "完成")
	_check(game.run.party[3].id == "tudi" and game.action_buttons[&"m3"].text.contains("土地公"), "编队换上土地公，按钮跟着换")
	game.queue_free()
	return true

func _test_tribulation() -> bool:
	var game = _new_game(save_path + ".jie")
	_to_creator(game)
	_press(game, "入山")
	_set_layer(game, 10)
	game.challenge_button.pressed.emit()
	_take_edict(game)
	var notice = game.tribulation_notice
	if not _check(game.state == &"jie_notice" and notice.is_visible_in_tree() and notice.table.get_child_count() == 12,
			"第十层先看渡劫告示，列出四个上阵的人"):
		game.queue_free()
		return false
	_press(game, "调整编队")
	_check(game.state == &"party", "从渡劫告示去编队")
	game.party_page._toggle("liyu")
	_press(game.party_page, "完成")
	_check(game.state == &"jie_notice" and notice.table.get_child(notice.table.get_child_count() - 2).text == "挡",
		"编队回来还是渡劫告示，并标出缺挡")
	_press(game, "迎接天劫")
	_check(game.state == &"boss" and game.run.tribulation() and game.run.boss_name() == "山神", "渡木劫，层主是山神")
	game.party_page.profile.set_party(["huohu", "liyu", "qingshe", "huayao"])
	game.run.set_members(game.profile.party())
	game._fill_member_buttons()
	if not _check(_fight(game, 11), "渡劫成功过层"):
		game.queue_free()
		return false
	_check(game.profile.realm().name == "筑基" and game.profile.owned().has("shanshen"), "渡劫破境，收服山神")
	game.queue_free()
	return true

func _test_relief() -> bool:
	var game = _new_game(save_path + ".relief")
	_to_creator(game)
	_press(game, "入山")
	_set_layer(game, 3)
	var before: int = game.profile.silver()
	game._show_place_notice()
	_check(game.state == &"place_notice" and not game.place_notice.get_node("%Cost").visible, "规矩未立则不写代价")
	_check(_press_prefix(game.place_notice, "驻留 · ") and game.state == &"farm" and game.profile.layer() == 3
		and game.profile.silver() > before and game.profile.relief_pending() == false, "驻留行善：不进层，得灵砂谢礼")
	_check(game.profile.narrative().aided_layers == [3], "行善记进叙事")
	game.queue_free()
	return true

func _set_layer(game, layer: int) -> void:
	var next: Dictionary = game.profile.state.duplicate(true)
	next.character.layer = layer
	game.profile._commit(next)
	game._enter_farm()

# 地点告示上的「接敕」。
func _take_edict(game) -> bool:
	return _press(game.place_notice, "接敕")

# 标题页 → 选角页 → 第一格空位进创角。
func _to_creator(game) -> void:
	_press(game, "进入游戏")
	_press(game, "创建角色")

func _count_text(node: Node, title: String) -> int:
	var total := 1 if node is Button and node.text == title and node.is_visible_in_tree() else 0
	for child in node.get_children():
		total += _count_text(child, title)
	return total

func _ticks(game, count: int) -> void:
	for _tick in range(count):
		game._physics_process(1.0 / 60.0)

# 选角页、离线收益、角色信息：两个角色互不串档，删人要按两下。
func _test_roster(game) -> bool:
	if not _check(game.profile.has_character() and game.active_slot == 0, "第一格有角色"):
		return false
	game._enter_farm()
	var first_layer: int = game.profile.layer()
	_check(game.hero_chip.visible and game.roster_button.visible, "挂机页有头像和返回选角")
	game.hero_chip.pressed.emit()
	_check(game.hero_sheet.visible and _count_text(game.hero_sheet, "返回选角") == 1, "点头像打开角色信息")
	# 进档以来挂到的灵砂（farm_silver）有的已入账、有的还攒着；按进档时的灵砂对账
	var silver_before: int = game.profile.silver() + game.pending_silver - game.farm_silver
	game.silver_rng.seed = 7
	_ticks(game, 900)
	_check(game.farm_kills > 0 and game.farm_seconds > 14.0, "挂机统计记下击杀和时长")
	_check(game.profile.silver() + game.pending_silver == silver_before + game.farm_silver, "挂机灵砂只在攒着或已入账")
	if not _check(_press(game.hero_sheet, "返回选角") and game.state == &"roster", "从角色信息回到选角"):
		return false
	var saved := Profile.new(Profile.slot_path(0, save_path))
	saved.load_profile()
	_check(saved.silver() == silver_before + game.farm_silver and saved.last_seen() > 0.0, "离开角色时灵砂与离开时刻写进存档")
	_check(_count_text(game.roster_page, "入山") == 1 and _count_text(game.roster_page, "创建角色") == Profile.MAX_CHARACTERS - 1,
		"选角页列出已有角色和剩下的空位")

	if not _check(_press(game, "创建角色") and game.active_slot == 1, "第二格进入创角"):
		return false
	game.selection.name_field.text = "  青崖子\n"
	_press(game, "入山")
	_check(game.state == &"farm" and game.profile.display_name() == "青崖子" and game.profile.layer() == 1
		and game.profile.save_path == Profile.slot_path(1, save_path), "第二个角色有自己的名号和存档")
	game._show_roster()
	_check(_count_text(game.roster_page, "入山") == 2, "两个角色都在选角页")

	# 第一格离开两小时：回来时补发离线收益，按效率五成计。
	var aged := Profile.new(Profile.slot_path(0, save_path))
	aged.load_profile()
	var now := Time.get_unix_time_from_system()
	aged.checkpoint(now - 7200.0, 0, 3000.0)
	var coins_before := aged.silver()
	game._play_slot(0)
	_check(game.profile.layer() == first_layer and game.offline_card.visible, "回到第一个角色弹出离线收益")
	var report: Dictionary = game.offline_card.report
	_check(int(report.kills) == 3000 and game.profile.silver() == coins_before + int(report.silver), "离线两小时按每时三千的五成发放并入账")
	_check(_press(game.offline_card, "收下") and not game.offline_card.visible, "收下后关掉离线收益")
	game._settle_offline()
	_check(not game.offline_card.visible, "刚结算过不再重复发")

	var capped := Profile.new(Profile.slot_path(0, save_path))
	capped.load_profile()
	capped.checkpoint(now - 86400.0, 0, 1000.0)
	var long_report := capped.offline_report(now)
	_check(int(long_report.counted) == Profile.OFFLINE_CAP_SECONDS and int(long_report.kills) == 6000, "离线最多计十二小时")

	game._show_roster()
	_check(_press(game.roster_page, "删除"), "可按删除")
	_check(FileAccess.file_exists(Profile.slot_path(1, save_path)) and FileAccess.file_exists(Profile.slot_path(0, save_path)),
		"第一下不删")
	_check(_press(game.roster_page, "确认删除") and _count_text(game.roster_page, "入山") == 1, "第二下删掉一个角色")
	_check(_press_named(game.roster_page, "返回") and game.state == &"title", "选角页可返回标题页")
	return true

func _press_prefix(node: Node, prefix: String) -> bool:
	if node is Button and node.text.begins_with(prefix) and node.is_visible_in_tree() and not node.disabled:
		node.pressed.emit()
		return true
	for child in node.get_children():
		if _press_prefix(child, prefix):
			return true
	return false

func _press(node: Node, title: String) -> bool:
	if node is Button and node.text == title and node.is_visible_in_tree() and not node.disabled:
		node.pressed.emit()
		return true
	for child in node.get_children():
		if _press(child, title):
			return true
	return false

# 只画图标的按钮按读屏名字找。
func _press_named(node: Node, title: String) -> bool:
	if node is Button and node.accessibility_name == title and node.is_visible_in_tree() and not node.disabled:
		node.pressed.emit()
		return true
	for child in node.get_children():
		if _press_named(child, title):
			return true
	return false

func _check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		printerr(message)
	return condition

func _test_settings(game) -> void:
	game._open_settings()
	var panel = game.settings
	var sliders: Array[Node] = panel.find_children("*", "HSlider", true, false)
	_check(sliders.size() == 3, "声音分类提供三条音量轨")
	for i in sliders.size():
		sliders[i].value = 0.35 + 0.1 * i
	panel.show_tab(1)
	_press(panel, "三倍")
	panel.show_tab(2)
	_check(_count_text(panel, "全自动") == 0, "打层主没有全自动，要自己按")
	_press(panel, "手动")
	_press(panel, "返回")
	var restarted = Main.instantiate()
	restarted.save_base = save_path
	restarted.settings_path = game.settings_path
	root.add_child(restarted)
	_check(restarted.battle_speed == 3 and int(restarted.control_mode) == 0, "新场景载入倍速与手动操作")
	for i in 3:
		var bus_index := AudioServer.get_bus_index(["Master", "Music", "SFX"][i])
		_check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(bus_index)), 0.35 + 0.1 * i), "重载音量总线 %d" % i)
	restarted._open_settings()
	_press(restarted.settings, "恢复默认")
	_check(restarted.battle_speed == 1 and int(restarted.control_mode) == 1, "恢复默认：一倍速、辅助")
	restarted.queue_free()
