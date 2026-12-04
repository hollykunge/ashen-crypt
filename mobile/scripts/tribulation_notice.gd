extends ColorRect

signal prepare_requested
signal challenge_requested
signal stay_requested

const Profile = preload("res://scripts/profile.gd")
const Roster = preload("res://scripts/roster.gd")
const Pigments = preload("res://scripts/pigments.gd")
const INK := Color("#f1dfb4")
const MUTED := Color("#c7bc9f")
const MISSING := Color("#e0806c")

@onready var table: GridContainer = %Comparison
@onready var center: CenterContainer = $Center

func configure(ui) -> void:
	color = Color(ui.NIGHT, 0.55)
	$Center/Panel.add_theme_stylebox_override("panel", ui.paper_box(1.0, 14))
	ui.heading_plate(%Title)
	%Layer.add_theme_color_override("font_color", ui.GOLD)
	%Description.add_theme_color_override("font_color", ui.INK)
	%Empty.add_theme_color_override("font_color", ui.MUTED)
	ui._restyle(%Prepare, false)
	ui._restyle(%Begin, true)
	ui._restyle(%Stay, false)
	%Prepare.pressed.connect(prepare_requested.emit)
	%Begin.pressed.connect(challenge_requested.emit)
	%Stay.pressed.connect(stay_requested.emit)
	center.resized.connect(_fit_dialog)
	_fit_dialog()

func _fit_dialog() -> void:
	# 主视口按竖屏拉伸。按短边换算，让横屏上的字和按钮保持可读大小。
	var short_edge := minf(center.size.x, center.size.y)
	var design_width := float(ProjectSettings.get_setting("display/window/size/viewport_width"))
	center.pivot_offset = center.size * 0.5
	center.scale = Vector2.ONE * maxf(1.0, short_edge / design_width)

## 渡劫告示：哪一行的劫、在第几层，下面列出上阵的人和他们的动作，缺哪种招就标出来
func present(profile: Profile, tribulation: String) -> void:
	var element := Profile.WuXing.stem_element(tribulation)
	var tint: Color = Pigments.GLOW[element]
	%Title.text = "%s劫当前" % Profile.WuXing.ELEMENT_NAMES[element]
	%Title.add_theme_color_override("font_color", tint)
	%Layer.text = "第 %d 层 · %s" % [profile.layer(), profile.realm().name]
	%Description.text = "劫中层主出招更快、更狠。入劫之前看看队里挡、闪、破、攻凑齐了没有。"
	for cell in table.get_children():
		cell.free()
	var members: Array = profile.party()
	table.visible = not members.is_empty()
	%Empty.visible = members.is_empty()
	var covered := {}
	for id in members:
		var action: StringName = Roster.action_of(id)
		covered[action] = true
		_add_cell(Roster.name_of(id), INK)
		_add_cell(Profile.WuXing.ELEMENT_NAMES[Roster.element_of(id)], Pigments.GLOW[Roster.element_of(id)])
		_add_cell(Roster.ACTION_NAMES[action], INK)
	var missing: Array[String] = []
	for action in [&"block", &"dodge", &"break", &"strike"]:
		if not covered.has(action):
			missing.append(Roster.ACTION_NAMES[action])
	if not missing.is_empty():
		_add_cell("缺", MISSING)
		_add_cell("、".join(missing), MISSING)
		_add_cell("土随机可补" if covered.has(&"random") else "", MUTED)
	show()
	%Begin.grab_focus()

func _add_cell(caption: String, ink: Color) -> void:
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text = caption
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", ink)
	table.add_child(label)
