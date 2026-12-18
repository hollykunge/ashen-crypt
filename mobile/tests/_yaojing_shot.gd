extends SceneTree

# 开发用：一个皮影角色同时摆几个动作（站直、备战、走、跑、出招），隔几帧拍一排，拼成一张图，
# 看动起来关节、裙片、飘带有没有露缝。
# 用法 godot --path mobile --script res://tests/_yaojing_shot.gd -- <底身目录> <输出 png> [动作,动作,...] [行数]

const CELL := Vector2i(760, 1000)
var rigs := []
var out := ""
var frame := 0
var rows := 6
var shots := []
var vp: SubViewport


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var who: String = args[0]
	out = args[1]
	var actions: Array = (args[2] if args.size() > 2 else "stand,ready,walk,run,attack").split(",")
	if args.size() > 3:
		rows = int(args[3])
	vp = SubViewport.new()
	vp.size = Vector2i(CELL.x * actions.size(), CELL.y)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Color(0.36, 0.38, 0.4)
	bg.size = Vector2(vp.size)
	bg.z_index = -100
	vp.add_child(bg)
	for i in actions.size():
		var rig = preload("res://prototype/cutout/cutout_rig.gd").new()
		vp.add_child(rig)
		rig.setup("res://prototype/cutout/%s/rig.json" % who, "res://prototype/cutout/%s/parts" % who)
		rig.attack_from = "ready"
		var h: float = rig.stand_height()
		rig.scale *= 760.0 / h
		rig.position = Vector2(CELL.x * i + CELL.x * 0.45, CELL.y - 60)
		var line := Line2D.new()
		line.points = [Vector2(CELL.x * i, CELL.y - 60), Vector2(CELL.x * (i + 1), CELL.y - 60)]
		line.width = 2
		line.default_color = Color(0.2, 0.2, 0.2)
		vp.add_child(line)
		var label := Label.new()
		label.text = actions[i]
		label.position = Vector2(CELL.x * i + 10, 10)
		vp.add_child(label)
		rig.play(actions[i])
		rigs.append(rig)


func _process(_delta: float) -> bool:
	frame += 1
	# 出招按 1.1 秒一招循环
	for rig in rigs:
		if rig.current_action() == "attack" and rig._action_t > rig.attack_end_time() + 0.3:
			rig.play("ready")
			rig.play("attack")
	if frame >= 40 and (frame - 40) % 9 == 0 and shots.size() < rows:
		RenderingServer.force_draw(false)
		shots.append(vp.get_texture().get_image())
	if shots.size() < rows:
		return false
	# 第 5 个参数 full：不缩小，看细节
	var half := not (OS.get_cmdline_user_args().size() > 4 and OS.get_cmdline_user_args()[4] == "full")
	var w := vp.size.x / 2 if half else vp.size.x
	var h := vp.size.y / 2 if half else vp.size.y
	var sheet := Image.create(w, h * rows, false, Image.FORMAT_RGBA8)
	for i in rows:
		var im: Image = shots[i]
		im.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i(0, h * i))
	sheet.save_png(out)
	return true
