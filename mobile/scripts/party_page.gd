extends VBoxContainer
## 编队页：从收进队伍的角色里挑最多四个上阵。点没上阵的就站到队尾，点已上阵的就下来。
## 上阵的顺序就是战斗里四个按钮的顺序（第一位站最前）。取代原来的锻造、行装页。

signal close_requested

const Roster = preload("res://scripts/roster.gd")
const ELEMENT_NAMES := {"jin": "金", "mu": "木", "shui": "水", "huo": "火", "tu": "土"}

var ui
var profile
var picked: Array = []
var lineup: HBoxContainer
var pool: GridContainer
var status: Label
var done: Button


func build(main) -> void:
	ui = main
	add_theme_constant_override("separation", 10)
	var title: Label = ui._label("编队", 25, ui.INK)
	ui.heading_plate(title)
	title.custom_minimum_size.y = 48
	add_child(title)
	add_child(_caption("最多四人上阵。战斗里四个按钮按这个顺序，一个按钮对一个人。"))
	lineup = HBoxContainer.new()
	lineup.add_theme_constant_override("separation", 6)
	add_child(lineup)
	add_child(_caption("金挡 · 水闪 · 木破 · 火攻 · 土随机。队里没有哪种，就接不了那种招牌。"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	pool = GridContainer.new()
	pool.columns = 2
	pool.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool.add_theme_constant_override("h_separation", 6)
	pool.add_theme_constant_override("v_separation", 6)
	scroll.add_child(pool)
	status = ui._label("", 13, ui.GOLD)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(status)
	done = ui._button("完成", true, 48)
	done.pressed.connect(_finish)
	add_child(done)


func open() -> void:
	picked = profile.party().duplicate()
	status.text = ""
	_refresh()


func _caption(text: String) -> Label:
	var label: Label = ui._label(text, 13, ui.MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


static func describe(id: String) -> String:
	var element := Roster.element_of(id)
	return "%s\n%s · %s" % [Roster.name_of(id), ELEMENT_NAMES[element], Roster.ACTION_NAMES[Roster.ACTIONS[element]]]


func _refresh() -> void:
	for child in lineup.get_children():
		child.queue_free()
	for child in pool.get_children():
		child.queue_free()
	for slot in Roster.PARTY_SIZE:
		var id: String = picked[slot] if slot < picked.size() else ""
		var tile: Button = ui._button(("%d  " % (slot + 1)) + describe(id) if not id.is_empty() else "%d  空" % (slot + 1), not id.is_empty(), 64)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.clip_text = true
		if not id.is_empty():
			tile.pressed.connect(_toggle.bind(id))
		else:
			tile.disabled = true
		lineup.add_child(tile)
	for id in profile.owned():
		var on: bool = picked.has(id)
		var tile: Button = ui._button(describe(id) + ("  · 已上阵" if on else ""), on, 56)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.tooltip_text = String(Roster.entry(id).note)
		tile.pressed.connect(_toggle.bind(id))
		pool.add_child(tile)
	done.disabled = picked.is_empty()


func _toggle(id: String) -> void:
	if picked.has(id):
		picked.erase(id)
	elif picked.size() < Roster.PARTY_SIZE:
		picked.append(id)
	else:
		status.text = "已经四人了，先点一个下来"
		return
	status.text = ""
	_refresh()


func _finish() -> void:
	if picked.is_empty():
		return
	if picked != profile.party() and not profile.set_party(picked):
		status.text = profile.storage_error if not profile.storage_error.is_empty() else "编队没存上"
		return
	close_requested.emit()
