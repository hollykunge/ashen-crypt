extends SceneTree

# 开发用：把女主穿上一套装备放大站着拍一张，核对关节是不是铆钉压铆钉。
# 用法 godot --path mobile --script res://tests/_joint_shot.gd -- <套装名，如 青蛇> <输出 png> [动作] [底身目录，默认 body_f_v2]

var ROOT := "res://prototype/cutout/body_f_v2/"
var rig
var out := ""
var frame := 0
var vp: SubViewport

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var style: String = args[0]
	out = args[1]
	if args.size() > 3:
		ROOT = "res://prototype/cutout/%s/" % args[3]
	# 窗口按项目设置是手机竖屏的小尺寸，另开一块大画布来画
	vp = SubViewport.new()
	vp.size = Vector2i(1100, 2300)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Color(0.36, 0.38, 0.4)
	bg.size = Vector2(1100, 2300)
	vp.add_child(bg)
	rig = preload("res://prototype/cutout/cutout_rig.gd").new()
	vp.add_child(rig)
	var outfit := {}
	for slot in ["armor", "gloves", "boots"]:
		if DirAccess.dir_exists_absolute(ROOT + "gear/%s/%s" % [slot, style]):
			outfit[slot] = ROOT + "gear/%s/%s" % [slot, style]
	rig.setup(ROOT + "rig.json", outfit)
	rig.scale *= 3.3
	rig.position = Vector2(500, 2250)
	rig.play(args[2] if args.size() > 2 else "stand")

func _process(_delta: float) -> bool:
	frame += 1
	if frame < 90:
		return false
	RenderingServer.force_draw(false)
	vp.get_texture().get_image().save_png(out)
	return true
