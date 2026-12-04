extends Control

const Battle = preload("res://scripts/party_battle.gd")
const Stage = preload("res://scripts/party_stage.gd")
const Sound = preload("res://scripts/sound.gd")
const Gothic = preload("res://scripts/gothic.gd")
const Profile = preload("res://scripts/profile.gd")
const PartyPage = preload("res://scripts/party_page.gd")
const CharacterPage = preload("res://scripts/character_page.gd")
const Roster = preload("res://scripts/roster.gd")
const TribulationNotice = preload("res://scripts/tribulation_notice.gd")
const PlaceNotice = preload("res://scripts/place_notice.gd")
const SideArt = preload("res://scripts/side_art.gd")
const BattleStrip = preload("res://scripts/battle_strip.gd")
const CampPouch = preload("res://scripts/camp_pouch.gd")
const TitlePage = preload("res://scripts/title_page.gd")
const CharacterSelect = preload("res://scripts/character_select.gd")
const HeroSheet = preload("res://scripts/hero_sheet.gd")
const OfflineCard = preload("res://scripts/offline_card.gd")
const CAMP = preload("res://art/ui-icons/stage-portrait.webp")
const WIDE_STAGE = preload("res://art/ui-icons/stage.webp")
const FONT = preload("res://art/fonts/body.ttf")
const HEADING_FONT = preload("res://art/fonts/heading.tres")

const NIGHT := Color("#182a2c")
const INK := Color("#f1dfb4")
const GOLD := Color("#e0b76c")
const MUTED := Color("#c7bc9f")
const IRON := Color("#233638")
const BORDER := Color("#b99350")
const CRIMSON := Color("#92271b")
## 四个出手按钮：第 i 个对编队第 i 位。键盘 1～4 或 J K L ;
const MEMBER_ACTIONS := [&"m0", &"m1", &"m2", &"m3"]
const MEMBER_KEYS := [KEY_J, KEY_K, KEY_L, KEY_SEMICOLON]

var run := Battle.new()
var profile := Profile.new()
var sounds := Sound.new()
var state: StringName = &"title"
# 测试把存档放到临时文件。
var save_base := Profile.SAVE_PATH
var active_slot := -1
# 挂机中每隔一会儿写一次存档：攒着的灵砂入账、记下最后在场的时刻（离线收益从这里起算）。
const CHECKPOINT_INTERVAL := 15.0
var farm_seconds := 0.0
var farm_kills := 0
var farm_silver := 0
var pending_silver := 0
var checkpoint_left := CHECKPOINT_INTERVAL
var silver_rng := RandomNumberGenerator.new()
var touches: Dictionary = {}
var action_buttons: Dictionary = {}
var action_glyphs: Dictionary = {}
var cooldown_sweeps: Dictionary = {}
var settings: Control
var preferences := ConfigFile.new()
var settings_path := "user://settings.cfg"

var safe: MarginContainer
var title_crop := AtlasTexture.new()
var camp: TextureRect
var battle_shade: TextureRect
var battle_identity: HBoxContainer
var battle_portrait: TextureRect
var selection: CharacterPage
var title_page: TitlePage
var roster_page: CharacterSelect
var hero_sheet: HeroSheet
var offline_card: OfflineCard
var hero_chip: Button
var hero_face: TextureRect
var roster_button: Button
var battle: VBoxContainer
var battle_header: GridContainer
var battle_tools: HBoxContainer
var pouch: CampPouch
var challenge_sweep: Gothic.Sweep

var announced_layer := 0
var farm_actions: HBoxContainer
var challenge_label: Label
var challenge_button: Button
var challenge_caption := ""
var boss_controls: VBoxContainer
var skill_row: HBoxContainer
var mode_button: Button
var speed_button: Button
var stop_route_button: Button
var next_layer_left := 0.0
var control_mode := Battle.ControlMode.ASSISTED
var battle_speed := 1
var tribulation_notice: TribulationNotice
var place_notice: PlaceNotice
var party_return_to_notice := false
var retry_until := 0.0
var original_design_size: Vector2i
var party_page: PartyPage
var life_meter: Gothic.Meter
var life_value: Label
var field: Stage

var strip: BattleStrip
var banner: VBoxContainer
var banner_title: Label
var banner_sub: Label
var banner_fade: Tween
var hint_time := 0.0
var boss_announced := false

func _ready() -> void:
	if OS.is_debug_build() and not OS.has_environment("UI_CAPTURE"):  # 调试版显示帧率，真机测性能用
		add_child(preload("res://scripts/perf_overlay.gd").new())
	original_design_size = get_window().content_scale_size
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var ui_style := Theme.new()
	ui_style.default_font = FONT
	ui_style.default_font_size = 16
	for control_type in ["OptionButton", "LineEdit", "PopupMenu", "CheckBox"]:
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			ui_style.set_color(key, control_type, INK)
		ui_style.set_color("font_disabled_color", control_type, MUTED)
	for key in ["normal", "hover", "pressed", "focus", "disabled"]:
		ui_style.set_stylebox(key, "OptionButton", _box(IRON, BORDER, 1, 6))
	ui_style.set_stylebox("panel", "PopupMenu", _box(NIGHT, BORDER, 1, 6))
	theme = ui_style
	add_child(sounds)
	preferences.load(settings_path)
	_load_preferences()
	run.feedback.connect(sounds.play)
	silver_rng.randomize()
	run.enemy_slain.connect(_on_enemy_slain)
	_build_view()
	resized.connect(_adapt_safe_area)
	_adapt_safe_area()
	_show_title()

func _build_view() -> void:
	var base := ColorRect.new()
	base.color = NIGHT
	_fill(base)
	add_child(base)

	camp = _image(CAMP)
	camp.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_fill(camp)
	add_child(camp)
	field = Stage.new()
	field.clip_contents = true
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field.run = run
	add_child(field)
	_fill(field)
	battle_shade = _image(_battle_gradient())
	battle_shade.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(battle_shade)
	_fill(battle_shade)

	safe = MarginContainer.new()
	_fill(safe)
	add_child(safe)
	var page := _vbox(0)
	safe.add_child(page)

	title_page = TitlePage.new()
	title_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	title_page.build(self)
	title_page.start_requested.connect(_show_roster)
	page.add_child(title_page)
	roster_page = CharacterSelect.new()
	roster_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_page.build(self)
	roster_page.play_requested.connect(_play_slot)
	roster_page.create_requested.connect(_create_in_slot)
	roster_page.back_requested.connect(_show_title)
	roster_page.hide()
	page.add_child(roster_page)

	selection = CharacterPage.new()
	selection.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_selection()
	page.add_child(selection)

	battle = _vbox(9)
	battle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(battle)
	_build_battle()
	party_page = PartyPage.new()
	party_page.profile = profile
	party_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	party_page.build(self)
	party_page.close_requested.connect(_close_party)
	party_page.hide()
	page.add_child(party_page)
	_build_overlay()

func _build_selection() -> void:
	selection.ui = self
	selection.profile = profile
	selection.journey_requested.connect(_begin_new_character)
	selection.back_requested.connect(_show_roster)

func _build_battle() -> void:
	battle.add_theme_constant_override("separation", 7)
	battle_header = GridContainer.new()
	battle_header.columns = 2
	battle_header.add_theme_constant_override("h_separation", 10)
	battle_header.add_theme_constant_override("v_separation", 5)
	battle.add_child(battle_header)
	var stage_info := _vbox(5)
	stage_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	battle_header.add_child(stage_info)

	# 顶栏左边：挂机时是头像和灵砂牌，连战时是队伍生命和三波记号。层数、地名在进层那一下用正中大字报。
	var camp_row := _hbox(8)
	stage_info.add_child(camp_row)
	hero_chip = _button("", false, 56)
	hero_chip.remove_meta(&"brush_fills")
	for style in ["normal", "hover", "pressed", "disabled", "focus"]:
		hero_chip.add_theme_stylebox_override(style, StyleBoxEmpty.new())
	hero_chip.custom_minimum_size = Vector2(56, 56)
	_describe(hero_chip, "角色信息")
	hero_chip.pressed.connect(_open_hero_sheet)
	hero_face = _image(SideArt.PORTRAIT)
	hero_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hero_chip.add_child(hero_face)
	_fill(hero_face)
	camp_row.add_child(hero_chip)
	pouch = CampPouch.new()
	pouch.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	camp_row.add_child(pouch)
	strip = BattleStrip.new()
	strip.waves = Battle.WAVE_SIZES.size()
	strip.hide()
	battle.add_child(strip)
	strip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var switches := _hbox(7)
	switches.size_flags_horizontal = Control.SIZE_SHRINK_END
	switches.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	battle_header.add_child(switches)
	battle_tools = _hbox(6)
	switches.add_child(battle_tools)
	mode_button = _icon_button(&"assist", "", false, Vector2(44, 44))
	mode_button.pressed.connect(_cycle_control_mode)
	battle_tools.add_child(mode_button)
	speed_button = _icon_button(&"speed1", "", false, Vector2(44, 44))
	speed_button.pressed.connect(_cycle_battle_speed)
	battle_tools.add_child(speed_button)
	stop_route_button = _icon_button(&"leave", "停止连战", false, Vector2(44, 44))
	stop_route_button.pressed.connect(_stop_route)
	stop_route_button.hide()
	battle_tools.add_child(stop_route_button)
	roster_button = _icon_button(&"leave", "返回选角", false, Vector2(44, 44))
	roster_button.pressed.connect(_show_roster)
	switches.add_child(roster_button)
	switches.add_child(_sound_button())

	var spring := _space(1)
	spring.size_flags_vertical = Control.SIZE_EXPAND_FILL
	battle.add_child(spring)
	banner = _vbox(2)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.alignment = BoxContainer.ALIGNMENT_CENTER
	banner_title = _label("", 25, Color("#f1dfb4"))
	banner_title.custom_minimum_size.x = 155
	banner_title.add_theme_stylebox_override("normal", _brush(CRIMSON))
	banner_sub = _label("", 15, GOLD)
	for line in [banner_title, banner_sub]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_constant_override("outline_size", 3)
		line.add_theme_color_override("font_outline_color", Color(NIGHT, 0.85))
		banner.add_child(line)
	spring.add_child(banner)
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.offset_top = 6.0
	banner.hide()
	farm_actions = _hbox(7)
	battle.add_child(farm_actions)
	# 底栏：编队、告示牌、出发。调息时出发键上转一圈读条，不报秒数。
	var party_button := _icon_button(&"pack", "编队", false, Vector2(56, 56))
	party_button.pressed.connect(_open_party)
	farm_actions.add_child(party_button)
	var notice_button := _icon_button(&"notice", "本层告示", false, Vector2(56, 56))
	notice_button.pressed.connect(_show_place_notice)
	farm_actions.add_child(notice_button)
	var push := Control.new()
	push.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	farm_actions.add_child(push)
	challenge_button = _button("", true, 44)
	challenge_button.custom_minimum_size.x = 124
	challenge_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	challenge_label = _label("", 16, INK)
	challenge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	challenge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	challenge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	challenge_button.add_child(challenge_label)
	_fill(challenge_label)
	challenge_button.pressed.connect(_challenge)
	challenge_sweep = Gothic.Sweep.new()
	challenge_button.add_child(challenge_sweep)
	_fill(challenge_sweep)
	farm_actions.add_child(challenge_button)
	for tile in [party_button, notice_button]:
		var glyph: Control = tile.get_node("Glyph")
		glyph.offset_left = -18.0
		glyph.offset_right = 18.0
		glyph.offset_top = -18.0
		glyph.offset_bottom = 18.0

	boss_controls = _vbox(5)
	battle.add_child(boss_controls)
	battle_identity = _hbox(5)
	stage_info.add_child(battle_identity)
	stage_info.move_child(battle_identity, 0)
	battle_identity.gui_input.connect(_hold_vitals)
	battle_portrait = _image(SideArt.PORTRAIT)
	battle_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	battle_portrait.custom_minimum_size = Vector2(43, 56)
	battle_identity.add_child(battle_portrait)
	var vitals := _vbox(2)
	vitals.custom_minimum_size.x = 64.0
	vitals.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	battle_identity.add_child(vitals)
	life_value = _label("", 11, INK)
	life_value.hide()
	vitals.add_child(life_value)
	life_meter = _meter(CRIMSON, 23)
	life_meter.lamps = true
	vitals.add_child(life_meter)
	# 四个出手按钮，一个对一个上阵角色：上面大字是动作，下面小字是谁。样子是占位，正式图交给 Codex。
	skill_row = _hbox(5)
	boss_controls.add_child(skill_row)
	for action in MEMBER_ACTIONS:
		_add_member_button(skill_row, action)
	_update_control_labels()

## 手动：四个都靠玩家按；辅助：火属性有空就自己打，接招牌靠玩家
func _cycle_control_mode() -> void:
	_clear_input()
	control_mode = Battle.ControlMode.MANUAL if control_mode != Battle.ControlMode.MANUAL else Battle.ControlMode.ASSISTED
	save_preference("battle", "mode", int(control_mode))
	_update_control_labels()

func _cycle_battle_speed() -> void:
	battle_speed = battle_speed % 3 + 1
	save_preference("battle", "speed", battle_speed)
	_update_control_labels()

# 按钮上不写字，名字留给读屏和长按提示。
func _update_control_labels() -> void:
	_set_icon(mode_button, &"manual" if control_mode == Battle.ControlMode.MANUAL else &"assist")
	_describe(mode_button, "手动" if control_mode == Battle.ControlMode.MANUAL else "辅助（火攻自动）")
	_restyle(mode_button, false)
	_set_icon(speed_button, StringName("speed%d" % battle_speed))
	_describe(speed_button, "%d×" % battle_speed)

func _hold_vitals(event: InputEvent) -> void:
	var pressed := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pressed = event.pressed
	elif event is InputEventScreenTouch:
		pressed = event.pressed
	else:
		return
	life_value.visible = pressed

# 正中一行大字，淡入、停一下、淡出。只在过层、层主登场、收服神仙这种时刻用。
func _announce(title: String, sub := "") -> void:
	banner.reset_size()
	banner_title.text = title
	banner_title.visible = not title.is_empty()
	banner_sub.text = sub
	banner_sub.visible = not sub.is_empty()
	if banner_fade != null:
		banner_fade.kill()
	banner.modulate.a = 0.0
	banner.show()
	banner_fade = create_tween()
	banner_fade.tween_property(banner, "modulate:a", 1.0, 0.25)
	banner_fade.tween_interval(1.3)
	banner_fade.tween_property(banner, "modulate:a", 0.0, 0.6)
	banner_fade.tween_callback(banner.hide)

func _hud_card(parent: Node, padding: int, opacity := 0.94) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", wash_box(opacity, padding))
	parent.add_child(card)
	var content := _vbox(4)
	card.add_child(content)
	return content

func _meter(ink: Color, height: int, segments: int = 0) -> Gothic.Meter:
	var bar := Gothic.Meter.new()
	bar.ink = ink
	bar.ticks = segments
	bar.custom_minimum_size.y = height
	return bar

func _build_overlay() -> void:
	tribulation_notice = preload("res://tribulation_notice.tscn").instantiate()
	add_child(tribulation_notice)
	tribulation_notice.configure(self)
	tribulation_notice.prepare_requested.connect(_open_party)
	tribulation_notice.challenge_requested.connect(_start_encounter.bind(true, true))
	tribulation_notice.stay_requested.connect(_close_notice)

	place_notice = preload("res://place_notice.tscn").instantiate()
	add_child(place_notice)
	place_notice.configure(self)
	place_notice.accept_requested.connect(_accept_edict)
	place_notice.aid_requested.connect(_aid_place)
	place_notice.refuse_requested.connect(_refuse_edict)

	hero_sheet = HeroSheet.new()
	add_child(hero_sheet)
	_fill(hero_sheet)
	hero_sheet.build(self)
	hero_sheet.roster_requested.connect(_show_roster)
	offline_card = OfflineCard.new()
	add_child(offline_card)
	_fill(offline_card)
	offline_card.build(self)

func _physics_process(delta: float) -> void:
	if is_instance_valid(settings):
		return
	if active_slot >= 0 and state not in [&"title", &"roster", &"selection"]:
		checkpoint_left -= delta
		if checkpoint_left <= 0.0:
			checkpoint_left = CHECKPOINT_INTERVAL
			_checkpoint()
	if state in [&"farm", &"jie_notice", &"place_notice"]:
		farm_seconds += delta
	hero_sheet.tick(self, delta)
	if state == &"next_layer":
		next_layer_left = maxf(0.0, next_layer_left - delta)
		run.step(delta, control_mode)
		if next_layer_left == 0.0:
			_challenge()
		return
	elif state in [&"farm", &"jie_notice", &"place_notice"]:
		run.step(delta)
	elif state == &"boss":
		for _tick in range(battle_speed):
			run.step(delta, control_mode)
			if not run.result.is_empty():
				_finish_challenge(run.result)
				break
	else:
		return
	_update_battle()

func _input(event: InputEvent) -> void:
	if is_instance_valid(settings):
		if event.is_action_pressed("ui_cancel"):
			_close_settings()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if key == KEY_ESCAPE:
			if offline_card.visible or hero_sheet.visible:
				offline_card.close()
				hero_sheet.close()
				get_viewport().set_input_as_handled()
				return
			match state:
				&"roster": _show_title()
				&"selection": _show_roster()
				&"party": _close_party()
				&"jie_notice": _close_notice()
				&"place_notice": _close_place_notice()
				&"boss", &"next_layer":
					if not run.continuous:
						return
					_stop_route()
				_: return
			get_viewport().set_input_as_handled()
			return
		if state == &"boss":
			var slot := MEMBER_KEYS.find(key)
			if slot < 0 and key >= KEY_1 and key <= KEY_4:
				slot = key - KEY_1
			if slot >= 0:
				_press_member(slot)
				get_viewport().set_input_as_handled()
				return
			match key:
				KEY_M: _cycle_control_mode()
				KEY_V: _cycle_battle_speed()
	if state != &"boss":
		return
	if event is InputEventScreenTouch:
		_handle_pointer(event.index, event.position, event.pressed and not event.canceled)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_pointer(-1, event.position, event.pressed)

func _handle_pointer(pointer: int, point: Vector2, pressed: bool) -> void:
	if not pressed:
		if touches.erase(pointer):
			_update_pressed()
			get_viewport().set_input_as_handled()
		return
	for slot in MEMBER_ACTIONS.size():
		var control: Button = action_buttons[MEMBER_ACTIONS[slot]]
		if control.disabled or not control.is_visible_in_tree() or not control.get_global_rect().has_point(point):
			continue
		touches[pointer] = MEMBER_ACTIONS[slot]
		_update_pressed()
		_press_member(slot)
		get_viewport().set_input_as_handled()
		return

func _press_member(slot: int) -> void:
	if state != &"boss":
		return
	var done := run.press(slot)
	if not done.is_empty():
		_update_battle()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_clear_input()
		_checkpoint()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_checkpoint()
	elif what == NOTIFICATION_APPLICATION_RESUMED and is_instance_valid(safe):
		_adapt_safe_area()
		# 手机切到后台时整个循环停了，回来按离开的时长补发挂机收益。
		if state in [&"farm", &"jie_notice", &"place_notice", &"party"]:
			_settle_offline()

# 开机、选角、创角三页共用山门背景，其余都收起。
func _show_camp_page(page: Control) -> void:
	_clear_input()
	battle.hide()
	field.hide()
	battle_shade.hide()
	party_page.hide()
	tribulation_notice.hide()
	place_notice.hide()
	hero_sheet.hide()
	offline_card.hide()
	banner.hide()
	_fit_window()
	camp.show()
	for other in [title_page, roster_page, selection]:
		other.visible = other == page

func _show_title() -> void:
	_leave_character()
	state = &"title"
	_show_camp_page(title_page)
	roster_page.save_base = save_base
	title_page.refresh(roster_page.count())

func _show_roster() -> void:
	_leave_character()
	state = &"roster"
	_show_camp_page(roster_page)
	roster_page.save_base = save_base
	roster_page.refresh()

func _show_selection() -> void:
	state = &"selection"
	_show_camp_page(selection)
	selection.start_new()

# 选中一格：换成那一格的存档，本次挂机的统计从零记。
func _use_slot(slot: int) -> void:
	_leave_character()
	active_slot = slot
	profile.save_path = Profile.slot_path(slot, save_base)
	profile.load_profile()
	farm_seconds = 0.0
	farm_kills = 0
	farm_silver = 0
	pending_silver = 0
	checkpoint_left = CHECKPOINT_INTERVAL
	announced_layer = 0
	retry_until = 0.0

func _create_in_slot(slot: int) -> void:
	_use_slot(slot)
	if profile.has_character():
		_show_roster()
		return
	if not profile.storage_error.is_empty():
		_show_roster()
		roster_page.show_error(profile.storage_error)
		return
	_show_selection()

func _play_slot(slot: int) -> void:
	_use_slot(slot)
	if not profile.has_character():
		_show_roster()
		roster_page.show_error(profile.storage_error if not profile.storage_error.is_empty() else "这一格没有角色")
		return
	_enter_farm()
	_settle_offline()

func _begin_new_character() -> void:
	_enter_farm()
	_checkpoint()

# 离开当前角色前：攒着的灵砂入账，记下离开的时刻。
func _leave_character() -> void:
	if active_slot < 0 or not profile.has_character():
		return
	_checkpoint()

func _checkpoint() -> void:
	if active_slot < 0 or not profile.has_character() or state in [&"title", &"roster", &"selection"]:
		return
	var measured := farm_kills / farm_seconds * 3600.0 if farm_seconds >= 120.0 else 0.0
	if profile.checkpoint(Time.get_unix_time_from_system(), pending_silver, measured):
		pending_silver = 0

func _settle_offline() -> void:
	if active_slot < 0 or not profile.has_character():
		return
	var now := Time.get_unix_time_from_system()
	var report := profile.offline_report(now)
	if not profile.claim_offline(report, now):
		_announce("", profile.storage_error)
		return
	if report.is_empty():
		return
	if state == &"farm":
		_update_battle()
	offline_card.present(self, report)

func _on_enemy_slain(_boss: bool) -> void:
	if run.challenging or active_slot < 0:
		return
	farm_kills += 1
	var coins := Profile.roll_farm_silver(silver_rng, profile.layer())
	pending_silver += coins
	farm_silver += coins

func _open_hero_sheet() -> void:
	if state != &"farm" or not profile.has_character():
		return
	_clear_input()
	hero_sheet.present(self)

func _enter_farm() -> void:
	_start_encounter(false)

func _start_encounter(challenge: bool, continuous_route := false) -> void:
	if not profile.has_character():
		return
	_clear_input()
	tribulation_notice.hide()
	place_notice.hide()
	battle.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	var leader := profile.leader()
	battle_portrait.texture = SideArt.portrait(leader)
	hero_face.texture = battle_portrait.texture
	hero_face.modulate = Roster.ELEMENT_TINTS[Roster.element_of(leader)].lerp(Color.WHITE, 0.67)
	var layer_tribulation := Profile.Realm.jie_ling_of(profile.layer())
	var tribulation := layer_tribulation if challenge else ""
	if state == &"party" and not challenge and run.dungeon_layer == profile.layer() and not run.challenging:
		# 从编队页回来：挂机接着打，只换人
		run.set_members(profile.party())
	else:
		run.reset(profile.layer(), profile.party(), challenge, tribulation, continuous_route)
		boss_announced = false
	state = &"boss" if challenge else &"farm"
	_fill_member_buttons()
	farm_actions.visible = not challenge
	challenge_caption = ("开始连战 · 第%d层" if layer_tribulation.is_empty() else "准备渡劫 · 第%d层") % profile.layer()
	challenge_label.text = "开始连战" if layer_tribulation.is_empty() else "准备渡劫"
	boss_controls.visible = challenge
	battle_identity.visible = challenge
	battle_tools.visible = challenge
	pouch.visible = not challenge
	hero_chip.visible = not challenge
	roster_button.visible = not challenge
	strip.visible = challenge
	strip.single = challenge and not run.continuous
	# 连战开场报层数和地名；单场冲层一上来就是层主，由层主登场那一下报。
	if challenge and run.continuous:
		_announce("第 %d 层" % profile.layer(), String(profile.place().get("name", "")))
	stop_route_button.visible = challenge and run.continuous
	if not challenge and announced_layer != profile.layer():
		announced_layer = profile.layer()
		var place := profile.place()
		var calamity := String(place.get("calamity", ""))
		_announce(String(place.get("name", "")), "第 %d 层%s" % [profile.layer(), " · %s灾" % calamity if not calamity.is_empty() else ""])

	selection.hide()
	title_page.hide()
	roster_page.hide()
	party_page.hide()
	_fit_window()
	camp.hide()
	field.set_camp_view(not challenge)
	field.show()
	battle_shade.visible = not run.continuous
	battle.show()
	_update_battle()
	field.queue_redraw()
	if challenge:
		sounds.play(&"start")

## 四个按钮写上编队里各人的动作和名字；不满四人的空位藏起来
func _fill_member_buttons() -> void:
	for slot in MEMBER_ACTIONS.size():
		var tile: Button = action_buttons[MEMBER_ACTIONS[slot]]
		tile.visible = slot < run.party.size()
		if not tile.visible:
			continue
		var member: Dictionary = run.party[slot]
		tile.text = "%s\n%s" % [Roster.ACTION_NAMES[member.action], member.name]
		tile.add_theme_color_override("font_color", Roster.ELEMENT_GLOW[member.element])
		_describe(tile, "%s · %s（%d）" % [member.name, Roster.ACTION_NAMES[member.action], slot + 1])

func _update_battle() -> void:
	if state != &"boss" and state != &"next_layer":
		var wait := maxi(profile.challenge_wait(), ceili(retry_until - Time.get_unix_time_from_system()))
		pouch.show_state(profile.silver() + pending_silver, run.hp, run.max_hp, profile.relief_pending())
		_describe(challenge_button, ("调息 %d 秒 · " % wait + challenge_caption) if wait > 0 else challenge_caption)
		challenge_sweep.show_amount(wait, Profile.CHALLENGE_COOLDOWN, false)
		return
	var target := run.telegraph()
	strip.current = run.wave_index
	strip.advancing = run.advancing
	var living := 0
	var total_health := 0
	var remaining_health := 0
	for foe in run.enemies:
		total_health += int(foe.max_hp)
		remaining_health += int(foe.hp)
		if foe.hp > 0:
			living += 1
	var boss_up := run.boss_wave() and not run.enemies.is_empty()
	strip.boss_ratio = float(remaining_health) / maxf(total_health, 1) if boss_up else -1.0
	strip.foes_total = 0 if run.boss_wave() else int(Battle.WAVE_SIZES[run.wave_index])
	strip.foes = 0 if run.advancing else living
	strip.warning = not target.is_empty() and boss_up
	strip.boss_name = run.boss_name() if boss_up else ""
	hint_time = fposmod(hint_time + get_physics_process_delta_time() * 7.0, TAU) if not target.is_empty() else 0.0
	if boss_up and not boss_announced and run.enemies[0].spawn > 0.0:
		boss_announced = true
		var tribulation := Profile.Realm.jie_ling_of(run.dungeon_layer)
		if not run.boss_god.is_empty():
			_announce(run.boss_name(), "守关神仙")
		elif not tribulation.is_empty():
			_announce("%s劫" % Profile.WuXing.ELEMENT_NAMES[Profile.WuXing.stem_element(tribulation)], run.boss_name())
	life_meter.set_amount(run.hp, run.max_hp)
	life_value.text = "生命 %d" % run.hp
	# 亮着的招牌对得上谁，谁的按钮就一明一暗；土随机的也跟着亮（赌一把）
	for slot in run.party.size():
		var member: Dictionary = run.party[slot]
		var action: StringName = MEMBER_ACTIONS[slot]
		var button: Button = action_buttons[action]
		button.disabled = run.advancing or member.cool > 0.0 or not run.result.is_empty()
		cooldown_sweeps[action].show_amount(member.cool, maxf(float(member.cool_total), 0.01), false)
		var cue: bool = not target.is_empty() and target.answered.is_empty() \
			and (member.action == target.sign or (member.action == &"random" and target.sign != &"strike"))
		button.self_modulate = Color.WHITE.lerp(Color("#ffd27a"), 0.5 + 0.5 * sin(hint_time)) if cue else Color.WHITE

func _challenge() -> void:
	if state not in [&"farm", &"next_layer"]:
		return
	if state == &"farm" and (profile.challenge_wait() > 0 or Time.get_unix_time_from_system() < retry_until):
		return
	# 连战途中不打断：敕令在起点就接过了，中途只在天劫层停下（渡劫告示）。
	if state == &"next_layer":
		_accept_edict()
		return
	# 从挂机主动进层：先看这是什么地方、仙界派你来做什么。
	_show_place_notice()

# 接敕：天劫层再过一道渡劫告示，其余直接进战斗。
func _accept_edict() -> void:
	place_notice.hide()
	var tribulation := Profile.Realm.jie_ling_of(profile.layer())
	if tribulation.is_empty():
		_start_encounter(true, true)
		return
	# 渡劫前先落回挂机，告示上的「调整编队」按本层算。
	if state == &"next_layer":
		_enter_farm()
	state = &"jie_notice"
	battle.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	tribulation_notice.present(profile, tribulation)

# 驻留行善：层数不前进，换灵砂谢礼和下一层的减益豁免。
func _aid_place() -> void:
	var place := profile.place()
	if not profile.aid_layer():
		_announce("", profile.storage_error)
		_close_place_notice()
		return
	_enter_farm()
	_announce(place.name, place.aid)

func _refuse_edict() -> void:
	var place := profile.place()
	if not profile.refuse_edict():
		_announce("", profile.storage_error)
		_close_place_notice()
		return
	_close_place_notice()
	_announce("抗敕", place.name)

func _show_place_notice() -> void:
	if not profile.has_character():
		return
	state = &"place_notice"
	battle.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	place_notice.present(profile)

func _close_place_notice() -> void:
	place_notice.hide()
	battle.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	state = &"farm"

func _close_notice() -> void:
	tribulation_notice.hide()
	battle.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	state = &"farm"

func _stop_route() -> void:
	if run.continuous and state in [&"boss", &"next_layer"]:
		_enter_farm()

func _open_party() -> void:
	if state not in [&"farm", &"jie_notice"]:
		return
	_checkpoint()
	party_return_to_notice = state == &"jie_notice"
	state = &"party"
	_clear_input()
	tribulation_notice.hide()
	battle.hide()
	field.hide()
	battle_shade.hide()
	camp.show()
	party_page.show()
	party_page.open()

func _close_party() -> void:
	_enter_farm()
	if party_return_to_notice:
		party_return_to_notice = false
		# 从渡劫告示进的编队，回来还该是渡劫告示 —— 不要再过一遍地点告示。
		_accept_edict()

func _finish_challenge(outcome: StringName) -> void:
	if outcome == &"defeat":
		retry_until = Time.get_unix_time_from_system() + Profile.CHALLENGE_COOLDOWN
		profile.start_challenge_cooldown()
		_enter_farm()
		return
	var old_layer := profile.layer()
	var final := old_layer == Battle.FINAL_LAYER
	var recruited = profile.advance_layer()
	if recruited == null:
		_enter_farm()
		_announce("", profile.storage_error)
		return
	retry_until = 0.0
	sounds.play(&"level")
	var is_breakthrough := not Profile.Realm.jie_ling_of(old_layer).is_empty()
	var news := ["收服%s" % Roster.name_of(recruited), "入队"] if not String(recruited).is_empty() else \
		(["封神", "天门已开"] if final else (["破境", String(profile.realm().name)] if is_breakthrough else []))
	# 收服了人就停下连战，让玩家去编队
	if run.continuous and String(recruited).is_empty() and not final:
		state = &"next_layer"
		next_layer_left = 0.65
		_clear_input()
		for action in MEMBER_ACTIONS:
			action_buttons[action].disabled = true
		if not news.is_empty():
			_announce(news[0], news[1])
		return
	_enter_farm()
	if not news.is_empty():
		_announce(news[0], news[1])

func _load_preferences() -> void:
	battle_speed = clampi(int(preferences.get_value("battle", "speed", 1)), 1, 3)
	control_mode = clampi(int(preferences.get_value("battle", "mode", Battle.ControlMode.ASSISTED)), 0, 1) as Battle.ControlMode
	for bus in ["Master", "Music", "SFX"]:
		sounds.set_volume(bus, float(preferences.get_value("audio", bus, 0.0 if bus == "SFX" else 1.0)))

func save_preference(section: String, key: String, value: Variant) -> void:
	preferences.set_value(section, key, value)
	var error := preferences.save(settings_path)
	if error != OK:
		push_error("保存设置失败 %s" % error_string(error))

func _open_settings() -> void:
	if is_instance_valid(settings):
		return
	_clear_input()
	settings = preload("res://scripts/settings_page.gd").new()
	settings.ui = self
	_fit_window()
	add_child(settings)
	_fill(settings)

func _close_settings() -> void:
	settings.queue_free()
	settings = null
	_fit_window()

func safe_content_rect() -> Rect2:
	var start := Vector2(safe.get_theme_constant("margin_left"), safe.get_theme_constant("margin_top"))
	var end := Vector2(safe.get_theme_constant("margin_right"), safe.get_theme_constant("margin_bottom"))
	return Rect2(start, size - start - end)

func _adapt_safe_area() -> void:
	var top := 12
	var bottom := 12
	var left := 16
	var right := 16
	if OS.has_feature("mobile"):
		var pixels := Vector2(DisplayServer.window_get_size())
		var insets := DisplayServer.get_display_safe_area()
		if pixels.x > 0 and pixels.y > 0 and insets.has_area():
			var ratio := size / pixels
			top += maxi(0, roundi(insets.position.y * ratio.y))
			left += maxi(0, roundi(insets.position.x * ratio.x))
			bottom += maxi(0, roundi((pixels.y - insets.end.y) * ratio.y))
			right += maxi(0, roundi((pixels.x - insets.end.x) * ratio.x))
	safe.add_theme_constant_override("margin_top", top)
	safe.add_theme_constant_override("margin_bottom", bottom)
	safe.add_theme_constant_override("margin_left", left)
	safe.add_theme_constant_override("margin_right", right)
	var wide := size.x >= size.y * 1.17
	farm_actions.size_flags_horizontal = Control.SIZE_SHRINK_END if wide else Control.SIZE_FILL
	farm_actions.custom_minimum_size.x = minf(320.0, size.x * 0.30) if wide else 0.0
	skill_row.custom_minimum_size.x = minf(480.0, size.x * 0.45) if wide else 0.0
	party_page.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if wide else Control.SIZE_FILL
	party_page.custom_minimum_size.x = minf(620.0, size.x * 0.65) if wide else 0.0
	battle_portrait.custom_minimum_size.x = 58.0 if wide else 43.0
	selection.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if wide else Control.SIZE_FILL
	selection.custom_minimum_size.x = minf(620.0, size.x * 0.65) if wide else 0.0
	_fit_window()

## 按横竖屏换底图和设计尺寸
func _fit_window() -> void:
	if party_page == null:
		return
	var window := get_window()
	var wide := window.size.x >= window.size.y * 1.17
	camp.texture = preload("res://art/piying/v4/river.webp") if wide else preload("res://art/piying/stage/river-portrait.webp")
	if state == &"title":
		title_crop.atlas = preload("res://art/piying/v4/title.webp") if wide else preload("res://art/piying/v4/title-tall.webp")
		var source := title_crop.atlas.get_size()
		var visible_size := size / maxf(size.x / source.x, size.y / source.y)
		title_crop.region = Rect2((source - visible_size) * Vector2(0.94, 0.52), visible_size)
		camp.texture = title_crop
	var design := Vector2i(original_design_size.y, original_design_size.x) if wide and (is_instance_valid(settings) or state in [&"title", &"party", &"roster", &"farm", &"boss", &"place_notice", &"jie_notice", &"next_layer"]) else original_design_size
	if window.content_scale_size != design:
		window.content_scale_size = design

func _held(action: StringName) -> bool:
	return touches.values().has(action)

func _clear_input() -> void:
	touches.clear()
	_update_pressed()

func _update_pressed() -> void:
	for action in action_buttons:
		action_buttons[action].set_pressed_no_signal(_held(action))

## 出手按钮（占位）：两行字，上面动作、下面名字；转圈读条是冷却
func _add_member_button(row: HBoxContainer, action: StringName) -> void:
	var tile := _button("", false, 64)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.toggle_mode = true
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.clip_text = true
	tile.add_theme_font_size_override("font_size", 17)
	row.add_child(tile)
	action_buttons[action] = tile
	var sweep := Gothic.Sweep.new()
	tile.add_child(sweep)
	_fill(sweep)
	cooldown_sweeps[action] = sweep

func portrait_back(button: Button) -> void:
	var glyph: Gothic.Glyph = button.get_node("Glyph")
	glyph.art = SideArt.portrait()
	glyph.offset_left = -26
	glyph.offset_top = -26
	glyph.offset_right = 26
	glyph.offset_bottom = 26
	glyph.queue_redraw()

func _sound_button() -> Button:
	var tile := _icon_button(&"pause", "设置", false, Vector2(44, 44))
	tile.pressed.connect(_open_settings)
	return tile

func _icon_button(symbol: StringName, title: String, accent: bool, minimum: Vector2) -> Button:
	var tile := _button("", accent, minimum.y)
	tile.custom_minimum_size = minimum
	_describe(tile, title)
	var glyph := Gothic.Glyph.new()
	glyph.name = "Glyph"
	glyph.ink = INK  # 皮牌上的镂刻图标
	tile.add_child(glyph)
	tile.draw.connect(func() -> void:
		var diameter := minf(tile.size.x, tile.size.y)
		var rect := Rect2((tile.size - Vector2.ONE * diameter) * 0.5, Vector2.ONE * diameter)
		var tint := Color("#c9b58b") if tile.button_pressed else Color.WHITE
		tile.draw_texture_rect(preload("res://art/ui-icons/badge.png"), rect, false, tint)
	)
	_restyle(tile, accent)
	glyph.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	glyph.offset_left = -13.0
	glyph.offset_right = 13.0
	glyph.offset_top = -13.0
	glyph.offset_bottom = 13.0
	if symbol == &"portal":
		glyph.offset_left = -23.0
		glyph.offset_right = 23.0
		glyph.offset_top = -23.0
		glyph.offset_bottom = 23.0
	elif symbol == &"pause":
		glyph.offset_left = -16.0
		glyph.offset_right = 16.0
		glyph.offset_top = -16.0
		glyph.offset_bottom = 16.0
	_set_icon(tile, symbol)
	return tile

func _describe(button: Button, title: String) -> void:
	button.accessibility_name = title
	button.tooltip_text = title

func _set_glyph(action: StringName, symbol: StringName) -> void:
	_set_icon(action_buttons[action], symbol)

func _set_icon(button: Button, symbol: StringName) -> void:
	var glyph: Gothic.Glyph = button.get_node("Glyph")
	glyph.symbol = symbol
	glyph.art = Gothic.Glyph.art_for(symbol) # 有出图的皮影图标就用图，没有画线条
	glyph.queue_redraw()

func _label(text: String, font_size: int, color: Color) -> Label:
	var title := Label.new()
	title.text = text
	if font_size >= 19:
		title.add_theme_font_override("font", HEADING_FONT)
	title.add_theme_font_size_override("font_size", font_size)
	title.add_theme_color_override("font_color", color)
	return title

func _button(text: String, accent: bool, height: float) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = height
	_restyle(button, accent)
	return button

# 普通与主操作分别使用深褐和朱红皮牌。
# 长牌承载文字，方牌承载图标。
const WASH := Color("#362221")

func _restyle(button: Button, accent: bool) -> void:
	var glyph := button.get_node_or_null("Glyph") as Gothic.Glyph
	if glyph != null:
		glyph.queue_redraw()
	var fill := CRIMSON if accent else WASH
	brush_button(button, [fill, fill.lightened(0.12), fill.darkened(0.25), Color(WASH, 0.35)])
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(color_name, INK)
	button.add_theme_color_override("font_disabled_color", Color(INK, 0.65))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = BORDER
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(4)
	button.add_theme_stylebox_override("focus", focus)

## 按状态选择皮牌染色。
## 窄按钮使用方牌，保留角钉比例。
const BRUSH_NARROW := 110.0

func brush_button(button: Button, fills: Array) -> void:
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # 小尺寸保留轮廓
	button.set_meta(&"brush_fills", fills)
	if button.has_meta(&"brush_shape"):
		button.remove_meta(&"brush_shape")  # 染色变化后刷新
	_fit_brush(button)
	if not button.has_meta(&"brush_watch"):
		button.set_meta(&"brush_watch", true)
		button.resized.connect(_fit_brush.bind(button))

func _fit_brush(button: Button) -> void:
	if not button.has_meta(&"brush_fills"):
		return
	var fills: Array = button.get_meta(&"brush_fills")
	var icon := button.get_node_or_null("Glyph") != null
	var compact := button.size.x < BRUSH_NARROW or button.text.contains("\n")
	var shape := 2 if icon else int(compact)
	if button.get_meta(&"brush_shape", -1) == shape:
		return
	button.set_meta(&"brush_shape", shape)
	for i in 4:
		var plate: StyleBox
		if icon:
			plate = StyleBoxEmpty.new()
		elif compact and (button.text.contains("\n") or button.custom_minimum_size.y < 28):
			var selected := (fills[0] as Color).is_equal_approx(CRIMSON)
			plate = _box(fills[i], GOLD if selected else BORDER.darkened(0.25), 2 if selected else 1, 3)
			(plate as StyleBoxFlat).set_corner_radius_all(4)
		else:
			plate = _brush(fills[i], (fills[0] as Color).is_equal_approx(CRIMSON))
			if compact:
				for side in [SIDE_LEFT, SIDE_RIGHT]:
					plate.set_content_margin(side, 8)
		button.add_theme_stylebox_override(["normal", "hover", "pressed", "disabled"][i], plate)

func _brush(fill: Color, primary := false) -> ArtPlate:
	var box := ArtPlate.new()
	if primary:
		box.texture = preload("res://art/piying/v4/ruyi.png")
	else:
		box.texture = preload("res://art/piying/v4/active.png") if fill.r >= CRIMSON.r - 0.02 else preload("res://art/piying/v4/button.png")
	var exposure := 1.0 + fill.get_luminance() - WASH.get_luminance()
	if fill.r < CRIMSON.r - 0.02:
		exposure *= 0.74
	box.modulate_color = Color(exposure, exposure, exposure, fill.a)
	box.full_height = true
	box.end_fraction = Vector2(0.085 if primary else 0.13, 0.45)
	# 文字避开端饰。
	box.set_content_margin(SIDE_TOP, 6)
	box.set_content_margin(SIDE_BOTTOM, 6)
	box.set_content_margin(SIDE_LEFT, 14)
	box.set_content_margin(SIDE_RIGHT, 20)
	return box

# 面板中央透光，四角保留刀刻云纹。
# 透明度区分空格，内边距保证文字避开边框。
const PAPER = preload("res://art/piying/v4/panel.png")



## 战场边缘的小面板使用窄边幕布框。
func wash_box(opacity := 0.9, padding := 6) -> ArtPlate:
	var wash := paper_box(opacity, padding)
	wash.corner_limit = 20
	wash.content_margin_left = padding + 14
	wash.content_margin_right = padding + 20
	wash.content_margin_top = padding + 2
	wash.content_margin_bottom = padding + 2
	return wash

func paper_box(opacity := 1.0, padding := 14) -> ArtPlate:
	var paper := ArtPlate.new()
	paper.texture = PAPER
	paper.backing = Color("#142e30", opacity * 0.83)
	paper.corner_limit = 20
	paper.modulate_color = Color(1, 1, 1, opacity * 0.90)
	var inset := maxi(padding, 6)
	paper.content_margin_left = inset + 2
	paper.content_margin_right = inset
	paper.content_margin_top = inset
	paper.content_margin_bottom = inset
	return paper

func _box(fill: Color, edge: Color, thickness: int, padding: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(thickness)
	box.set_corner_radius_all(1)
	box.shadow_color = Color("#372a1b18")
	box.shadow_size = 2
	box.shadow_offset = Vector2(1, 2)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		box.set_content_margin(side, padding)
	return box

func _image(texture: Texture2D) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image

func _battle_gradient() -> GradientTexture2D:
	var shade := Gradient.new()
	shade.offsets = PackedFloat32Array([0.0, 0.20, 0.74, 1.0])
	shade.colors = PackedColorArray([Color("#182a2c50"), Color("#182a2c00"), Color("#182a2c00"), Color("#182a2c40")])
	var texture := GradientTexture2D.new()
	texture.gradient = shade
	texture.width = 2
	texture.height = 256
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	return texture

func _vbox(gap: int) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", gap)
	return stack

func _hbox(gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	return row

func _space(amount: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2.ONE * amount
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer

func _fill(control: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func heading_plate(label: Label) -> void:
	var plate := ArtPlate.new()
	plate.texture = preload("res://art/piying/v4/heading.png")
	plate.full_height = true
	plate.end_fraction = Vector2(0.18, 0.45)
	plate.set_content_margin_all(0)
	label.add_theme_stylebox_override("normal", plate)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", HEADING_FONT)
