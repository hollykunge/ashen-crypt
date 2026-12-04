extends VBoxContainer
## 创角：选一只领头的妖精、起个名号就入山。五只妖精都会收进队伍，领头的站编队第一位。
## 原来的命格（日干、月令、时辰）和出身只管锻造数值，锻造删掉后一并去掉了。

signal journey_requested
signal back_requested

const Profile = preload("res://scripts/profile.gd")
const Roster = preload("res://scripts/roster.gd")
const WuXing = preload("res://scripts/rules/wuxing.gd")
const SideArt = preload("res://scripts/side_art.gd")
const BAD := Color("#ff9a79")

var ui
var profile: Profile
var draft := {"yaojing": Roster.DEFAULT}
var creator: VBoxContainer
var portrait: TextureRect
var portrait_frame: PortraitFrame
var portrait_tag: Label
var reading: Label
var error: Label
var name_field: LineEdit
var choice_buttons := {}

func _ready() -> void:
	creator = ui._vbox(6)
	creator.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(creator)
	_build_creator()

func show_home() -> void:
	creator.show()
	error.hide()
	_refresh_creator()

# 每次从选角页进来都是一张新档：名号清空
func start_new() -> void:
	name_field.text = ""
	show_home()

func _build_creator() -> void:
	_header(creator, "选领头的妖精", "五妖同行", true, true)
	_build_portrait()
	var page_area := PanelContainer.new()
	page_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_area.add_theme_stylebox_override("panel", ui.paper_box(1.0, 9))
	creator.add_child(page_area)
	var scroller := ScrollContainer.new()
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page_area.add_child(scroller)
	var choices := _grid(scroller, 1)
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in Roster.ids():
		var element := Roster.element_of(id)
		var button := _button("%s · %s%s · %s" % [Roster.name_of(id), WuXing.ELEMENT_NAMES[element],
			Roster.ACTION_NAMES[Roster.action_of(id)], Roster.YAOJING[id].note], 46, _choose.bind(id))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 16)
		choices.add_child(button)
		choice_buttons[id] = button

	error = _text("", 12, BAD)
	error.hide()
	creator.add_child(error)
	name_field = LineEdit.new()
	name_field.placeholder_text = "名号（可不填，最多 %d 字）" % Profile.NAME_LIMIT
	name_field.max_length = Profile.NAME_LIMIT
	name_field.custom_minimum_size.y = 40
	name_field.add_theme_font_size_override("font_size", 15)
	name_field.add_theme_color_override("font_color", ui.INK)
	name_field.add_theme_color_override("font_placeholder_color", ui.MUTED)
	name_field.add_theme_stylebox_override("normal", ui._box(Color(ui.NIGHT, 0.96), ui.BORDER, 1, 9))
	name_field.add_theme_stylebox_override("focus", ui._box(Color(ui.NIGHT, 0.96), ui.GOLD, 1, 9))
	creator.add_child(name_field)
	var commit := _button("入山", 50, _create)
	commit.add_theme_font_override("font", ui.HEADING_FONT)
	commit.add_theme_font_size_override("font_size", 23)
	ui._restyle(commit, true)
	creator.add_child(commit)
	_refresh_creator()

func _build_portrait() -> void:
	var frame := Control.new()
	frame.custom_minimum_size.y = 300
	frame.clip_contents = true
	creator.add_child(frame)
	var backing := Panel.new()
	backing.add_theme_stylebox_override("panel", ui.paper_box(0.9, 0))
	ui._fill(backing)
	frame.add_child(backing)

	portrait = ui._image(SideArt.PORTRAIT)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ui._fill(portrait)
	portrait.offset_left = 12.0
	portrait.offset_right = -12.0
	portrait.offset_top = 18.0
	portrait.offset_bottom = -64.0
	frame.add_child(portrait)

	portrait_frame = PortraitFrame.new()
	ui._fill(portrait_frame)
	frame.add_child(portrait_frame)

	portrait_tag = _text("", 17, ui.INK)
	portrait_tag.autowrap_mode = TextServer.AUTOWRAP_OFF
	portrait_tag.position = Vector2(16, 12)
	portrait_tag.add_theme_constant_override("outline_size", 7)
	portrait_tag.add_theme_color_override("font_outline_color", ui.NIGHT)
	frame.add_child(portrait_tag)

	var summary := PanelContainer.new()
	summary.add_theme_stylebox_override("panel", ui.paper_box(1.0, 8))
	frame.add_child(summary)
	summary.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	summary.offset_left = 8
	summary.offset_right = -8
	summary.offset_top = -58
	summary.offset_bottom = -8
	reading = _text("", 13, ui.INK)
	summary.add_child(reading)

func _choose(id: String) -> void:
	draft.yaojing = id
	_refresh_creator()

func _refresh_creator() -> void:
	for id in choice_buttons:
		ui._restyle(choice_buttons[id], draft.yaojing == id)
	var element := Roster.element_of(draft.yaojing)
	portrait.texture = SideArt.portrait(draft.yaojing)
	portrait.modulate = Roster.ELEMENT_TINTS[element].lerp(Color.WHITE, 0.67)
	portrait_frame.tint = Roster.ELEMENT_GLOW[element].lerp(ui.GOLD, 0.68)
	portrait_frame.queue_redraw()
	portrait_tag.text = "%s · %s · %s" % [Roster.name_of(draft.yaojing), WuXing.ELEMENT_NAMES[element],
		Roster.ACTION_NAMES[Roster.action_of(draft.yaojing)]]
	reading.text = "五只妖精都会入队，领头的站第一位。打服守关神仙还能再收人。"

func _create() -> void:
	var named := draft.duplicate()
	named.name = name_field.text
	if profile.create_character(named):
		journey_requested.emit()
	else:
		error.text = profile.storage_error if not profile.storage_error.is_empty() else "没能建档"
		error.show()

class PortraitFrame extends Control:
	var tint := Color("#e0b76c")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var corner := PackedVector2Array([Vector2(0, 17), Vector2.ZERO, Vector2(23, 0),
			Vector2(23, 4), Vector2(5, 4), Vector2(5, 12)])
		for sign_x in [1.0, -1.0]:
			var origin := Vector2(5.0 if sign_x > 0.0 else size.x - 5.0, 5.0)
			draw_set_transform(origin, 0.0, Vector2(sign_x, 1.0))
			draw_polyline(corner, Color(tint, 0.76), 1.0, true)


func _header(parent: VBoxContainer, title: String, subtitle: String, sound_button: bool = true, back: bool = false) -> void:
	var row: HBoxContainer = ui._hbox(6)
	var panel := PanelContainer.new()
	var backing: ArtPlate = ui.paper_box(0.98, 0)
	backing.set_content_margin_all(4)
	panel.add_theme_stylebox_override("panel", backing)
	parent.add_child(panel)
	panel.add_child(row)
	if back:
		var leave: Button = ui._icon_button(&"back", "返回", false, Vector2(48, 48))
		leave.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		leave.pressed.connect(func() -> void: back_requested.emit())
		row.add_child(leave)
	var stack: VBoxContainer = ui._vbox(0)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(stack)
	var upper := _text(subtitle, 12, ui.GOLD)
	stack.add_child(upper)
	var nameplate := _text(title, 23, ui.INK)
	nameplate.add_theme_font_override("font", ui.HEADING_FONT)
	nameplate.add_theme_color_override("font_outline_color", ui.NIGHT)
	nameplate.add_theme_constant_override("outline_size", 6)
	ui.heading_plate(nameplate)
	nameplate.add_theme_constant_override("outline_size", 1)
	stack.add_child(nameplate)
	if sound_button:
		var sound: Button = ui._sound_button()
		sound.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sound)

func _grid(parent: Node, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	parent.add_child(grid)
	return grid

func _card(parent: Node) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", ui.paper_box(1.0, 10))
	parent.add_child(panel)
	var box: VBoxContainer = ui._vbox(4)
	panel.add_child(box)
	return box

func _button(text: String, height: int, callback: Callable) -> Button:
	var button: Button = ui._button(text, false, height)
	button.add_theme_font_size_override("font_size", 13 if height < 47 else 17)
	button.pressed.connect(callback)
	return button

func _text(text: String, pixels: int, color: Color) -> Label:
	var label: Label = ui._label(text, pixels, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
