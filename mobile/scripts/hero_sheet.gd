extends "res://scripts/sheet.gd"

# 角色信息与挂机统计：点挂机页左上角的头像打开。数值每半秒跟着场上刷新一次。

signal roster_requested

const Profile = preload("res://scripts/profile.gd")
const Roster = preload("res://scripts/roster.gd")
const SideArt = preload("res://scripts/side_art.gd")
const WuXing = preload("res://scripts/rules/wuxing.gd")

var profile: Profile
var run
var live: Dictionary = {}
var refresh_left := 0.0

func present(main) -> void:
	profile = main.profile
	run = main.run
	_fit_width()
	_rebuild(main)
	open()

func tick(main, delta: float) -> void:
	if not visible:
		return
	refresh_left -= delta
	if refresh_left > 0.0:
		return
	refresh_left = 0.5
	_fill_live(main)

func _rebuild(main) -> void:
	_clear()
	live.clear()
	_title("角色信息")
	var leader: String = profile.leader()
	var element := Roster.element_of(leader)

	var top: HBoxContainer = ui._hbox(12)
	body.add_child(top)
	var face: TextureRect = ui._image(SideArt.portrait(leader))
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.custom_minimum_size = Vector2(66, 86)
	face.modulate = Roster.ELEMENT_TINTS[element].lerp(Color.WHITE, 0.67)
	top.add_child(face)
	var names: VBoxContainer = ui._vbox(2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(names)
	names.add_child(ui._label(profile.display_name(), 24, ui.INK))
	names.add_child(_text("%s领头 · 收进队伍 %d 人" % [Roster.name_of(leader), profile.owned().size()], 13, ui.GOLD))
	names.add_child(_text("%s · 第 %d 层" % [profile.realm().name, profile.layer()], 13, ui.MUTED))

	_section("修行")
	var place := profile.place()
	live.journey = _pairs([["所在", String(place.get("name", ""))], ["地气", Profile.ling_caption(profile.ling())],
		["灵砂", ""]])
	body.add_child(live.journey)

	_section("上阵")
	var lineup: Array = []
	for id in profile.party():
		lineup.append([Roster.name_of(id), "%s · %s" % [WuXing.ELEMENT_NAMES[Roster.element_of(id)], Roster.ACTION_NAMES[Roster.action_of(id)]]])
	lineup.append(["队伍生命", ""])
	live.stats = _pairs(lineup)
	body.add_child(live.stats)

	_section("挂机统计")
	live.farm = _pairs([["本次挂机", ""], ["击杀", ""], ["灵砂", ""]])
	body.add_child(live.farm)
	body.add_child(_text("离线时按每时 %d 击杀的五成结算，最多计 12 小时。" % roundi(profile.kills_per_hour()), 12, ui.MUTED))

	var row: HBoxContainer = ui._hbox(8)
	body.add_child(row)
	var back: Button = ui._button("返回选角", false, 44)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(func() -> void: roster_requested.emit())
	row.add_child(back)
	var done: Button = ui._button("关闭", true, 44)
	done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done.pressed.connect(close)
	row.add_child(done)
	_fill_live(main)

func _put(grid: GridContainer, row: int, value: String) -> void:
	var label: Label = grid.get_child(row * 2 + 1)
	label.text = value

func _fill_live(main) -> void:
	if live.is_empty():
		return
	_put(live.journey, 2, "%d" % (profile.silver() + int(main.pending_silver)))
	_put(live.stats, profile.party().size(), "%d / %d" % [int(run.hp), int(run.max_hp)])
	var seconds: float = main.farm_seconds
	_put(live.farm, 0, clock(seconds))
	_put(live.farm, 1, _rate(main.farm_kills, seconds))
	_put(live.farm, 2, _rate(main.farm_silver, seconds))

static func _rate(count: int, seconds: float) -> String:
	if seconds < 10.0:
		return "%d" % count
	return "%d · 每时 %d" % [count, roundi(count / seconds * 3600.0)]
