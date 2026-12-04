extends Control
## 横版小队战场（占位版）：左边四人站一排，右边精怪；招牌、推近出手的人、压暗背景、跳字。
## 只画，不结算（party_battle.gd）。招牌、特效、神仙皮影等正式美术交给 Codex，
## 要画什么见 docs/art/party-battle-art-brief.md；这里的圆牌、色块都是占位。

const Battle = preload("res://scripts/party_battle.gd")
const Roster = preload("res://scripts/roster.gd")
const SideArt = preload("res://scripts/side_art.gd")
const MonsterArt = preload("res://scripts/monster_art.gd")
const FxArt = preload("res://scripts/fx_art.gd")
const PuppetHero = preload("res://scripts/puppet_hero.gd")
const ATMOSPHERE = preload("res://scripts/atmosphere.gdshader")
const PORTRAIT_RIVER = preload("res://art/piying/stage/river-portrait.webp")
const BANK = preload("res://art/piying/stage/bank.png")
const MOON = preload("res://art/piying/stage/moon.png")
const REEDS = preload("res://art/piying/stage/reeds.png")

## 站位（占画面宽度的比例）：我方第 0 位站最前，往左排；敌方三个台位
const PARTY_X := [0.40, 0.29, 0.18, 0.07]
const ENEMY_X := [0.64, 0.76, 0.88]
const BOSS_X := 0.74
## 地面线（占画面高度）
const FLOOR := 0.70
## 推近出手那个人的倍率、背景压暗的深度
const FOCUS_ZOOM := 1.16
const FOCUS_DIM := 0.5
## 招牌颜色（占位）
const SIGN_INK := {&"block": Color("#d6cdb6"), &"dodge": Color("#9dbbe8"), &"break": Color("#a9d9a6"), &"strike": Color("#f2a083")}
const SEAL := Color("#92271b")
const GOLD := Color("#e0b76c")
const NIGHT := Color("#182a2c")

var run: Battle
## 挂机时画面不推近、少抖
var camp_view := false
var puppets := {}  # 角色 id -> PuppetHero
var backdrop := TextureRect.new()
var shade := ColorRect.new()
var shake := 0.0
var shake_seed := 0.0
var zoom := 1.0
var zoom_pivot := Vector2.ZERO


func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	backdrop.show_behind_parent = true
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	backdrop.set_anchors_preset(PRESET_FULL_RECT)
	add_child(backdrop)
	var light := ShaderMaterial.new()
	light.shader = ATMOSPHERE
	light.set_shader_parameter("grade", 0.0)
	light.set_shader_parameter("vignette", 0.45)
	light.set_shader_parameter("warm", 0.0)
	light.set_shader_parameter("night", 0.12)
	shade.material = light
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	shade.set_anchors_preset(PRESET_FULL_RECT)
	add_child(shade)


## 进场：换背景、按编队换皮影
func set_camp_view(active: bool) -> void:
	camp_view = active
	shake = 0.0
	var plate: Dictionary = SideArt.plate_for(run.dungeon_layer if run != null else 1)
	var wide := size.x >= size.y * 1.17
	backdrop.texture = plate.texture if wide else PORTRAIT_RIVER
	_sync_puppets()


func _sync_puppets() -> void:
	if run == null:
		return
	var wanted := {}
	for member in run.party:
		wanted[member.id] = true
		if not puppets.has(member.id):
			var puppet := PuppetHero.new(Roster.body_of(member.id))
			add_child(puppet)
			puppets[member.id] = puppet
	for id in puppets.keys():
		if not wanted.has(id):
			puppets[id].queue_free()
			puppets.erase(id)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or run == null:
		for puppet in puppets.values():
			puppet.set_active(false)
		return
	if puppets.size() != run.party.size():
		_sync_puppets()
	for pulse in run.pulses:
		shake = minf(1.0, shake + float(pulse.power) * (0.15 if camp_view else 0.35))
	run.pulses.clear()
	shake = maxf(0.0, shake - delta * 2.2)
	shake_seed += delta * 47.0
	# 推近出手的那个人：前 30% 推进去，后面慢慢拉回
	var wish := 1.0
	if not camp_view and not run.focus.is_empty():
		var t := 1.0 - float(run.focus.left) / Battle.FOCUS_TIME
		wish = lerpf(1.0, FOCUS_ZOOM, minf(t / 0.3, 1.0) * (1.0 - smoothstep(0.6, 1.0, t)))
		zoom_pivot = _member_feet(int(run.focus.slot))
	zoom = lerpf(zoom, wish, 1.0 - exp(-delta * 14.0))
	pivot_offset = zoom_pivot
	scale = Vector2.ONE * zoom
	queue_redraw()


func _height() -> float:
	var wide := size.x >= size.y * 1.17
	return minf(size.y * (0.30 if wide else 0.17), size.x * (0.13 if wide else 0.22))


func _floor_y() -> float:
	return size.y * FLOOR


func _member_feet(slot: int) -> Vector2:
	return Vector2(size.x * PARTY_X[clampi(slot, 0, 3)], _floor_y() + (6.0 if slot % 2 else 0.0))


func _enemy_feet(enemy: Dictionary) -> Vector2:
	var x: float = BOSS_X if enemy.get("boss", false) else ENEMY_X[clampi(int(enemy.slot), 0, 2)]
	return Vector2(size.x * x, _floor_y() + (5.0 if int(enemy.slot) % 2 else 0.0))


func _enemy_by_serial(serial: int) -> Dictionary:
	for enemy in run.enemies:
		if enemy.serial == serial:
			return enemy
	return {}


func _draw() -> void:
	if run == null or size.x <= 0.0:
		return
	var amplitude := 10.0 * pow(shake, 1.5)
	var jitter := Vector2(sin(shake_seed * 2.9), cos(shake_seed * 3.7)) * amplitude
	_draw_ground(jitter)
	var focus_slot := int(run.focus.get("slot", -1)) if not camp_view else -1
	var target := run.telegraph()
	for fallen in run.fallen_enemies:
		_draw_fallen(fallen, jitter)
	for enemy in run.enemies:
		if enemy.spawn <= 0.0:
			_draw_enemy(enemy, jitter)
	for slot in run.party.size():
		if slot != focus_slot:
			_draw_member(slot, jitter)
	# 有人出手：其余压暗，她和她打的那只提到最前
	if focus_slot >= 0 and focus_slot < run.party.size():
		var t := 1.0 - float(run.focus.left) / Battle.FOCUS_TIME
		var dim := FOCUS_DIM * minf(t / 0.2, 1.0) * (1.0 - smoothstep(0.7, 1.0, t))
		draw_rect(Rect2(-size, size * 3.0), Color(0, 0, 0, dim))
		var hit := _enemy_by_serial(int(_focus_effect().get("enemy", -1)))
		if not hit.is_empty() and hit.spawn <= 0.0:
			_draw_enemy(hit, jitter)
		_draw_member(focus_slot, jitter)
	for effect in run.effects:
		_draw_effect(effect, jitter)
	if not target.is_empty():
		_draw_sign(target, jitter)
	_draw_popups(jitter)
	_draw_near()


func _focus_effect() -> Dictionary:
	for i in range(run.effects.size() - 1, -1, -1):
		if int(run.effects[i].get("member", -1)) == int(run.focus.get("slot", -2)):
			return run.effects[i]
	return {}


func _draw_ground(jitter: Vector2) -> void:
	var side := minf(size.x * 0.23, size.y * 0.17)
	draw_texture_rect(MOON, Rect2(Vector2(size.x * 0.12, size.y * 0.16), MOON.get_size() * (side / MOON.get_width())), false, Color(1, 0.94, 0.83, 0.9))
	var top := _floor_y() - size.y * 0.025 + jitter.y
	var height := size.y - top
	var tile := BANK.get_size() * (height / BANK.get_height() * 0.5)
	var x := -fposmod(jitter.x, tile.x)
	var flip := false
	while x < size.x:
		draw_texture_rect(BANK, Rect2(Vector2(x + (tile.x if flip else 0.0), top), Vector2(-tile.x if flip else tile.x, tile.y)), false)
		x += tile.x
		flip = not flip
	draw_rect(Rect2(0, top + tile.y, size.x, size.y), Color("#0b1d1f"))


func _draw_member(slot: int, jitter: Vector2) -> void:
	var member: Dictionary = run.party[slot]
	var puppet: PuppetHero = puppets.get(member.id)
	if puppet == null:
		return
	var feet := _member_feet(slot) + jitter
	var height := _height() * (0.94 if slot > 0 else 1.0)
	puppet.fit(height / PuppetHero.SPRITE_HEIGHT, get_viewport().get_final_transform().get_scale().x)
	puppet.set_active(true)
	var offset := Vector2.ZERO
	var act: StringName = member.act
	var phase := clampf(float(member.act_t) / Battle.ACT_TIME, 0.0, 1.0)
	if member.hurt_t >= 0.0:
		puppet.drive(&"hurt", float(member.hurt_t) / Battle.ACT_TIME, 0.0, false, [])
	elif act in [&"strike", &"break"]:
		puppet.drive(&"attack", phase, 0.0, false, [])
		offset.x = sin(phase * PI) * height * 0.35
	else:
		puppet.drive(&"", 0.0, 0.0, false, [])
		if act == &"dodge":
			offset.x = -sin(phase * PI) * height * 0.3
	# 神仙还没有皮影，借底身按属性染色（占位）
	var ink := Color.WHITE
	if Roster.is_god(member.id):
		ink = Roster.ELEMENT_GLOW[member.element]
	if member.cool > 0.0 and act == &"":
		ink = ink.darkened(0.15)
	puppet.draw(self, feet + offset, 1.0, ink)
	if act == &"block":
		var shield_ink: Color = Roster.ELEMENT_GLOW[member.element]
		draw_arc(feet + Vector2(height * 0.22, -height * 0.5), height * 0.42, -1.2, 1.2, 24, Color(shield_ink, 1.0 - phase), 4.0, true)


func _draw_enemy(enemy: Dictionary, jitter: Vector2) -> void:
	var feet := _enemy_feet(enemy) + jitter
	var height := _height() * (1.35 if enemy.boss else 0.85)
	var frame := MonsterArt.IDLE_FRAME
	if enemy.sign != &"" and enemy.windup > 0.0:
		frame = MonsterArt.WINDUP_FRAME
	elif enemy.strike_t > 0.0:
		frame = MonsterArt.STRIKE_FRAME if enemy.strike_t > 0.15 else MonsterArt.FOLLOW_THROUGH_FRAME
	if enemy.stagger > 0.0:
		feet.x += sin(run.elapsed * 40.0) * 2.0
	var art := MonsterArt.variant(int(enemy.art), run.encounter_stem)
	var flash := clampf(float(enemy.hit) / 0.18, 0.0, 1.0)
	var ink := Color.WHITE.lerp(Color(1.5, 1.4, 1.3), flash)
	if enemy.poison > 0.0:
		ink = ink.lerp(Color("#9fd39a"), 0.35)
	draw_set_transform(feet, 0.0, Vector2(-1.0, 1.0))
	MonsterArt.draw_frame(self, art, frame, height, ink)
	draw_set_transform(Vector2.ZERO)
	if enemy.hp < enemy.max_hp:
		var width := height * 0.6
		var origin := feet - Vector2(width * 0.5, height * 1.05)
		draw_rect(Rect2(origin - Vector2.ONE, Vector2(width + 2.0, 5.0)), Color("#241b37"))
		draw_rect(Rect2(origin, Vector2(width * float(enemy.hp) / float(enemy.max_hp), 3.0)), Color("#f0a580"))


func _draw_fallen(fallen: Dictionary, jitter: Vector2) -> void:
	var feet := _enemy_feet(fallen) + jitter
	var height := _height() * (1.35 if fallen.boss else 0.85)
	var alpha := 1.0 - smoothstep(0.45, 0.8, float(fallen.age))
	draw_set_transform(feet, 0.0, Vector2(-1.0, 1.0))
	MonsterArt.draw_frame(self, MonsterArt.variant(int(fallen.art), run.encounter_stem),
		8 + clampi(floori(float(fallen.age) / 0.12), 0, 3), height, Color(Color("#4a2a22"), alpha))
	draw_set_transform(Vector2.ZERO)


## 招牌（占位）：红圆牌上写挡/闪/破/攻，外圈金线按亮牌剩余时间走；下面小字写是什么招
func _draw_sign(enemy: Dictionary, jitter: Vector2) -> void:
	var feet := _enemy_feet(enemy) + jitter
	var height := _height() * (1.35 if enemy.boss else 0.85)
	var radius := clampf(height * 0.2, 16.0, 34.0)
	var center := feet - Vector2(0.0, height * 1.05 + radius + 10.0)
	var left := float(enemy.windup) / maxf(float(enemy.windup_total), 0.01)
	var answered: bool = not String(enemy.answered).is_empty()
	var pulse := 1.0 + 0.08 * sin(run.elapsed * 14.0) * (1.0 - left)
	draw_circle(center, radius * pulse + 3.0, Color(NIGHT, 0.85))
	draw_circle(center, radius * pulse, GOLD.darkened(0.2) if answered else SEAL)
	draw_arc(center, radius * pulse + 3.0, -PI / 2.0, -PI / 2.0 + TAU * left, 40, GOLD, 3.0, true)
	var font := get_theme_default_font()
	var text: String = Battle.SIGN_NAMES[enemy.sign]
	var pixels := roundi(radius * 1.15)
	var glyph := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	var base := center + Vector2(-glyph.x * 0.5, glyph.y * 0.32)
	draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, SIGN_INK[enemy.sign].lightened(0.3))
	var move: String = Battle.SIGN_MOVES[enemy.sign]
	var small := font.get_string_size(move, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	var below := center + Vector2(-small.x * 0.5, radius + 18.0)
	draw_string_outline(font, below, move, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, NIGHT)
	draw_string(font, below, move, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GOLD)


func _draw_effect(effect: Dictionary, jitter: Vector2) -> void:
	var progress := 1.0 - float(effect.life) / maxf(float(effect.duration), 0.01)
	if effect.type == &"impact":
		var enemy := _enemy_by_serial(int(effect.enemy))
		if enemy.is_empty():
			return
		var height := _height() * (1.35 if enemy.boss else 0.85)
		var feet := _enemy_feet(enemy) + jitter - Vector2(0.0, height * 0.45)
		var pixels := height / FxArt.ART_HEIGHT
		draw_set_transform(feet, 0.0, Vector2(-pixels, pixels))
		FxArt.draw(self, &"crit" if effect.critical else &"hit", String(effect.element), progress, FxArt.ART_HEIGHT * 0.6)
		draw_set_transform(Vector2.ZERO)


func _draw_popups(jitter: Vector2) -> void:
	var font := get_theme_default_font()
	for popup in run.popups:
		var alpha := minf(float(popup.life) * 3.0, 1.0)
		var rise := (1.0 - float(popup.life) / 0.9) * 26.0
		var origin: Vector2
		if popup.has("member"):
			origin = _member_feet(int(popup.member)) - Vector2(0.0, _height() * 1.1)
		else:
			var enemy := _enemy_by_serial(int(popup.enemy))
			var feet := _enemy_feet(enemy if not enemy.is_empty() else {"slot": popup.slot})
			origin = feet - Vector2(0.0, _height() * 1.0)
		origin += jitter - Vector2(0.0, rise)
		var kind: StringName = popup.kind
		var pixels := 26 if kind == &"crit" else (20 if kind == &"call" else 18)
		var ink := Color("#ffe1ae")
		match kind:
			&"crit": ink = Color("#ffb45e")
			&"hurt": ink = Color("#ff7a68")
			&"heal": ink = Color("#a9d9a6")
			&"call": ink = GOLD
		var text: String = popup.text
		var extent := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
		var at := origin - Vector2(extent.x * 0.5, 0.0)
		if kind == &"call":
			draw_rect(Rect2(at - Vector2(6, extent.y * 0.8), extent + Vector2(12, 4)), Color(SEAL, alpha * 0.9))
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 4, Color(NIGHT, alpha))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(ink, alpha))


func _draw_near() -> void:
	var reeds := minf(size.x * 0.3, (size.y - _floor_y()) * 0.7 * REEDS.get_width() / REEDS.get_height())
	var tall := reeds * REEDS.get_height() / REEDS.get_width()
	draw_texture_rect(REEDS, Rect2(-reeds * 0.31, size.y - tall, reeds, tall), false)
	draw_set_transform(Vector2(size.x, 0), 0, Vector2(-1, 1))
	draw_texture_rect(REEDS, Rect2(-reeds * 0.44, size.y - tall, reeds, tall), false)
	draw_set_transform(Vector2.ZERO)
