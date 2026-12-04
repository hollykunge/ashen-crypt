extends SceneTree
# 开发用：不开画面，用全自动（招牌都按对）、辅助（招牌不按）、手动（谁都不按）三种打法各打几层，看胜负、耗时、挨打次数。
# 用法 godot --headless --path mobile --script res://tests/_balance_run.gd
const Battle = preload("res://scripts/party_battle.gd")
const Roster = preload("res://scripts/roster.gd")

func _initialize() -> void:
	var party := Roster.default_party("qingshe", Roster.starting_owned())
	print("party=", party)
	for layer in [1, 10, 25, 50]:
		for mode in [Battle.ControlMode.AUTOMATIC, Battle.ControlMode.ASSISTED, Battle.ControlMode.MANUAL]:
			var b := Battle.new()
			b.reset(layer, party, true, "", true)
			var t := 0.0
			while b.result.is_empty() and t < 300.0:
				b.step(1.0 / 60.0, mode)
				t += 1.0 / 60.0
			print("layer %d mode %d -> %s in %.1fs hp %d/%d hits %d boss=%s" % [layer, mode, b.result, t, b.hp, b.max_hp, b.hits_taken, b.boss_name()])
	var farm := Battle.new()
	farm.reset(5, party)
	var t := 0.0
	while t < 120.0:
		farm.step(1.0 / 60.0)
		t += 1.0 / 60.0
	print("farm 120s kills=%d hits=%d regroup=%s" % [farm.kills, farm.hits_taken, farm.regroup_left])
	quit()
